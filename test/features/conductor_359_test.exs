defmodule Conductor.Features.Conductor359Test do
  # dendral/conductor#359: when the Engineer limit is full, a Card in Build that waits its turn shows "waiting for an
  # Engineer" on the Progress page and in the to-do lists, and Conductor sends the Owner no Delay for it.
  # The scenarios run as the tests of conductor#203 do: the Owner drags each Card into Build on the test GitHost
  # (test/support/adapters/git_host/fake.ex), each drag runs one board reconcile, and each Poller pass runs the Engineers
  # Sensor and the Clock at a fixed time, then each Command they picked. The Owner saves the Engineer limit through the
  # API, with the Owner's proof (`Conductor.Test.APIRequests.save_settings/2`). The TechLead runs, as in production:
  # `engineer-waiting` is a quiet Cause, so Conductor types no list for it and the Wait waits for no read
  # (conductor#446).
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper, the test GitHost and the test Engineer are named processes.
  use Cabbage.Feature, async: false, file: "conductor-359.feature"

  import Conductor.BoardActions, only: [drag_into_build: 1, reconcile: 0]
  import Conductor.Test.APIRequests, only: [save_settings: 2]
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest
  import ConductorWeb.DisplayLoads, only: [loaded: 1]

  alias Conductor.Adapters.Activepieces.Flow
  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.BoardActions
  alias Conductor.Core.Events.StopChanged
  alias Conductor.FakeAISession
  alias Conductor.Inputs.HookPass
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.StateKeeper.Stops
  alias Conductor.Runtime.Storage.Stop
  alias Conductor.StateKeeperReads

  @endpoint ConductorWeb.Endpoint

  # Tue 2026-12-08, 9:00 AM EST.
  @t0 ~U[2026-12-08 14:00:00Z]

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    {:ok, board} = BoardActions.start_board()

    # The test config starts no TechLead; this test turns it on, as conductor_275_test.exs does.
    old = Application.get_env(:conductor, :tech_lead)
    Application.put_env(:conductor, :tech_lead, true)
    on_exit(fn -> Application.put_env(:conductor, :tech_lead, old) end)

    # Each scenario starts with a new StateKeeper: it has typed no list yet.
    :ok = Supervisor.terminate_child(Conductor.WorkSupervisor, StateKeeper)
    {:ok, _pid} = Supervisor.restart_child(Conductor.WorkSupervisor, StateKeeper)
    FakeAISession.start(:tech_lead, "the first prompt of the TechLead")
    tech_lead_line("Stop", DateTime.add(@t0, -60))

    Map.put(board, :conn, build_conn())
  end

  # Scenario: The Engineer limit is full

  defgiven ~r/^the Engineer limit is 1\z/, _, %{conn: conn} do
    _saved = save_settings(conn, %{"max_running_cards" => 1})
    :ok
  end

  defgiven ~r/^an Engineer works on a Card in Build\z/, _, %{card: first} do
    drag_into_build(first)
    pass(0)
    assert FakeAISession.running?(first)
    :ok
  end

  defwhen ~r/^the Owner moves a second Card into Build\z/, _, _context do
    second = new_card()
    drag_into_build(second)
    pass(60)
    {:ok, %{second: second}}
  end

  defthen ~r/^the second Card shows "waiting for an Engineer"\z/,
          _,
          %{conn: conn, card: first, second: second} do
    assert first in FakeAISession.starts()
    refute second in FakeAISession.starts()
    assert [%Stop{cause: "engineer-waiting", ended_at: nil}] = stops(second)

    # The Stop needs no action of the TechLead, so Conductor types no list into its session (conductor#446).
    pass(70)
    assert typed() == []

    # The TechLead's to-do list on the Progress page shows the words of the Stop.
    pass(3 * 60)
    {:ok, view, _html} = live(conn, "/progress")
    _html = loaded(view)
    assert has_element?(view, "#tech-lead-to-do-#{dom(second)}", "Waiting for an Engineer")
    :ok
  end

  defthen ~r/^after 11 minutes Conductor has sent no Delay for the second Card\z/,
          _,
          %{conn: conn, second: second} do
    StateKeeperReads.subscribe_to_events()
    pass(12 * 60)

    assert [%Stop{cause: "engineer-waiting", ended_at: nil, delayed_at: nil}] = stops(second)
    refute_received {:event, %StopChanged{card: ^second}}
    assert Flow.alerts(second) == []

    {:ok, view, _html} = live(conn, "/progress")
    _html = loaded(view)
    refute has_element?(view, "#owner-to-do-#{dom(second)}")
    assert has_element?(view, "#tech-lead-to-do-#{dom(second)}", "Waiting for an Engineer")
    :ok
  end

  # Scenario: The Card gets its turn

  defgiven ~r/^a Card that waits for an Engineer\z/, _, %{conn: conn, card: first} do
    _saved = save_settings(conn, %{"max_running_cards" => 1})
    drag_into_build(first)
    pass(0)
    second = new_card()
    drag_into_build(second)
    pass(60)
    assert first in FakeAISession.starts()
    refute second in FakeAISession.starts()
    assert [%Stop{cause: "engineer-waiting", ended_at: nil}] = stops(second)
    {:ok, %{second: second}}
  end

  # The Owner takes the first Card off the Board, so Conductor ends its Engineer (conductor#58).
  defwhen ~r/^the first Card leaves Build\z/, _, %{card: first} do
    Fake.move(first, nil)
    reconcile()
    refute FakeAISession.running?(first)
    pass(120)
    :ok
  end

  defthen ~r/^Conductor starts the Engineer of the waiting Card\z/, _, %{second: second} do
    assert second in FakeAISession.starts()
    assert FakeAISession.running?(second)
    :ok
  end

  defthen ~r/^its Stop "waiting for an Engineer" ends\z/, _, %{second: second} do
    pass(180)

    assert [%Stop{cause: "engineer-waiting", ended_at: %DateTime{}, delayed_at: nil}] =
             stops(second)

    :ok
  end

  # conductor#575: the build queue gets the look of the merge queue. D runs; A, B and C wait in Board order.

  defgiven ~r/^the Engineer limit is 1, the Engineer of Card D runs, and A, B and C wait in Build in that order\z/,
           _,
           %{conn: conn, card: d} do
    _saved = save_settings(conn, %{"max_running_cards" => 1})
    drag_into_build(d)
    pass(0)
    assert FakeAISession.running?(d)

    [a, b, c] = [new_card(), new_card(), new_card()]
    Enum.each([a, b, c], &drag_into_build/1)

    # D is at the bottom of the Build column: when its Engineer ends, its Card waits again behind A, B and C
    # (conductor#654).
    Fake.set_order("Build", [a, b, c, d])
    reconcile()
    pass(30)
    assert engineer_starts() == [d]
    {:ok, %{d: d, a: a, b: b, c: c}}
  end

  defwhen ~r/^the StateKeeper gives the Build queue\z/, _, _context do
    pass(60)
    :ok
  end

  defthen ~r/^the Engineers panel shows D's Lane card on top, then the strips of A, B and C in that order\z/,
          _,
          %{conn: conn, d: d, a: a, b: b, c: c} do
    {:ok, view, _html} = live(conn, "/progress")
    _html = loaded(view)
    assert has_element?(view, lane(d) <> "[data-top]")
    assert strips(view) == Enum.map([d, a, b, c], &dom/1)

    # The count of the panel counts only D as running.
    assert has_element?(view, "#lanes header p", "1 running, 3 on deck")
    {:ok, %{view: view}}
  end

  defthen ~r/^the pill of A, B and C shows "On deck"\z/, _, %{view: view, a: a, b: b, c: c} do
    for card <- [a, b, c], do: assert(has_element?(view, lane(card) <> "-pill", "On deck"))
    :ok
  end

  defthen ~r/^the Stop text of A says "next", of B "1 ahead in the build queue", and of C "2 ahead in the build queue"\z/,
          _,
          %{a: a, b: b, c: c} do
    assert places([a, b, c]) == [
             "next",
             "1 ahead in the build queue",
             "2 ahead in the build queue"
           ]

    :ok
  end

  defthen ~r/^no Stop of A, B or C is a Delay\z/, _, %{a: a, b: b, c: c} do
    pass(30 * 60)

    for card <- [a, b, c] do
      assert [%Stop{cause: "engineer-waiting", ended_at: nil, delayed_at: nil}] = stops(card)
      assert Flow.alerts(card) == []
    end

    :ok
  end

  defwhen ~r/^the Owner moves C to the top of the Build column\z/, _, %{d: d, a: a, b: b, c: c} do
    pass(60)
    ids = Enum.map([a, b, c], &(&1 |> stops() |> hd() |> Map.fetch!(:id)))
    Fake.set_order("Build", [c, d, a, b])
    reconcile()
    pass(90)
    {:ok, %{ids: ids}}
  end

  defthen ~r/^the Stop text of C says "next", of A "1 ahead in the build queue", and of B "2 ahead in the build queue"\z/,
          _,
          %{a: a, b: b, c: c, ids: ids} do
    assert places([c, a, b]) == [
             "next",
             "1 ahead in the build queue",
             "2 ahead in the build queue"
           ]

    # Each Stop keeps its id: the place changes its text, and starts no new Stop.
    assert Enum.map([a, b, c], &(&1 |> stops() |> hd() |> Map.fetch!(:id))) == ids
    :ok
  end

  defthen ~r/^the strips show C, A and B in that order\z/, _, %{
    conn: conn,
    d: d,
    a: a,
    b: b,
    c: c
  } do
    {:ok, view, _html} = live(conn, "/progress")
    _html = loaded(view)
    assert strips(view) == Enum.map([d, c, a, b], &dom/1)
    :ok
  end

  defwhen ~r/^the Engineer of D ends\z/, _, %{d: d} do
    pass(60)
    :ok = FakeAISession.stop(d)
    pass(90)
    pass(120)
    :ok
  end

  defthen ~r/^Conductor starts the Engineer of A\z/, _, %{d: d, a: a} do
    assert engineer_starts() == [d, a]
    assert FakeAISession.running?(a)
    :ok
  end

  defthen ~r/^the Stop text of B says "next", and of C "1 ahead in the build queue"\z/,
          _,
          %{b: b, c: c} do
    assert places([b, c]) == ["next", "1 ahead in the build queue"]
    :ok
  end

  # The Cards whose Engineer Conductor started, in order: the TechLead's session is no Engineer.
  defp engineer_starts, do: FakeAISession.starts() -- [:tech_lead]

  # The text of the open `engineer-waiting` Stop of each Card of `cards`.
  defp places(cards) do
    for card <- cards do
      [%Stop{cause: "engineer-waiting", ended_at: nil, text: text}] = card |> stops() |> open()
      text
    end
  end

  defp open(stops), do: Enum.filter(stops, &is_nil(&1.ended_at))

  # The Cards of the Lane cards of the Engineers panel, in page order, as the page names them.
  defp strips(view) do
    view
    |> render()
    |> LazyHTML.from_fragment()
    |> LazyHTML.query("#lanes-stack > article")
    |> LazyHTML.attribute("id")
    |> Enum.map(&String.replace_prefix(&1, "lanes-stack-", ""))
  end

  # The Lane card of `card`, as the page names it: `conductor#12` gives `#lanes-stack-conductor-12`.
  defp lane(card), do: "#lanes-stack-" <> dom(card)

  defp new_card do
    card = "conductor##{System.unique_integer([:positive])}"
    Fake.add_card(card)
    card
  end

  # One pass of the Poller, `seconds` after @t0: the Engineers Sensor and the Clock, then each Command it picked.
  # Each Delay alert goes to the recorded alert flow (conductor#207).
  defp pass(seconds) do
    StopsPass.run(DateTime.add(@t0, seconds))
    Flow.with_flow(fn -> Oban.drain_queue(queue: :default) end)
    :ok
  end

  # The state line of the TechLead's session: the end of a turn.
  defp tech_lead_line("Stop", at),
    do: HookPass.send(:tech_lead, "Stop", at, %{"last_assistant_message" => "Done."})

  # Each list that Conductor typed into the TechLead's session.
  defp typed, do: for({:tech_lead, text} <- FakeAISession.notices(), do: text)

  # `card` as the page names its to-do row: `conductor#12` gives `conductor-12`.
  defp dom(card), do: String.replace(card, "#", "-")

  defp stops(card) do
    {:ok, stops} = Stops.of_card(card)
    stops
  end
end
