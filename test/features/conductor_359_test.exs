defmodule Conductor.Features.Conductor359Test do
  # dendral/conductor#359: when the Engineer limit is full, a Card in Build that waits its turn shows "waiting for an
  # Engineer" on the Progress page and in the to-do lists, and Conductor sends the Owner no Delay for it.
  # The scenarios run as the tests of conductor#203 do: the Owner drags each Card into Build on the test GitHost
  # (test/support/adapters/git_host/fake.ex), each drag runs one board reconcile, and each Poller pass runs the Engineers
  # Sensor and the Clock at a fixed time, then each Command they picked. The Owner saves the Engineer limit through the
  # API, with the Owner's proof (`Conductor.Test.APIRequests.save_settings/2`). The TechLead runs and reads its to-do
  # list, as in production: a Wait that it did not read in time reaches the Owner as `not-acknowledged`
  # (conductor#275), which is not the Delay of the Stop.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper, the test GitHost and the test Engineer are named processes.
  use Cabbage.Feature, async: false, file: "conductor-359.feature"

  import Conductor.BoardActions, only: [drag_into_build: 1, reconcile: 0]
  import Conductor.Test.APIRequests, only: [save_settings: 2]
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest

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

    # The TechLead's list in its session names the Stop, and the TechLead reads it in its next turn.
    assert [list] = typed()
    assert list =~ "#{second} waiting for an Engineer (engineer-waiting)"
    tech_lead_line("UserPromptSubmit", DateTime.add(@t0, 70), list)
    pass(70)
    tech_lead_line("Stop", DateTime.add(@t0, 80))
    pass(80)

    # The TechLead's to-do list on the Progress page shows the words of the Stop.
    pass(3 * 60)
    {:ok, view, _html} = live(conn, "/progress")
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

  # The state line of the TechLead's session: `prompt` is the text that started a turn.
  defp tech_lead_line("UserPromptSubmit", at, prompt),
    do: HookPass.send(:tech_lead, "UserPromptSubmit", at, %{"prompt" => prompt})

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
