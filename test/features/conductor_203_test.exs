defmodule Conductor.Features.Conductor203Test do
  # dendral/conductor#203: the Owner sets how many Engineers run at one time, and a Card in Build waits its turn in
  # Board order. The Engineer limit follows the change failure rate of the last 7 days.
  # The scenarios run on the test GitHost (test/support/adapters/git_host/fake.ex) and the test Engineer
  # (test/support/fake_ai_session.ex): the Owner drags each Card into Build, and each drag runs one board reconcile and
  # one pass of the Engineers Sensor, then each Command they picked (`Conductor.BoardActions`). The Owner saves each
  # Setting through the API, with the Owner's proof, as the Controls page tells the Owner to.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper, the test GitHost and the test Engineer are named processes.
  use Cabbage.Feature, async: false, file: "conductor-203.feature"

  import Conductor.BoardActions, only: [drag_into_build: 1, reconcile: 0]
  import Conductor.Test.APIRequests, only: [as: 3]
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.BoardActions
  alias Conductor.FakeAISession
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.Storage.Measure
  alias Conductor.Runtime.Storage.Repo
  alias Conductor.StateKeeperReads
  alias Conductor.Test.LinuxUserHeader

  @endpoint ConductorWeb.Endpoint

  # Mon 2026-12-07, 9:00 AM EST: the week 2026-W49 has ended, so its measures are the last 7 days.
  @t0 ~U[2026-12-07 14:00:00Z]

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    {:ok, board} = BoardActions.start_board()
    Map.put(board, :conn, build_conn())
  end

  # Scenario: A Card waits at the limit

  defgiven ~r/^the Engineer limit is 2 and two Engineers run\z/, _, %{conn: conn, card: a} do
    save(conn, %{"max_running_cards" => 2})
    b = new_card()
    drag_into_build(a)
    drag_into_build(b)
    assert Enum.sort(FakeAISession.starts()) == Enum.sort([a, b])
    {:ok, %{running: [a, b]}}
  end

  defwhen ~r/^the Owner moves a third Card into Build\z/, _, _context do
    c = new_card()
    drag_into_build(c)
    pass(10)
    {:ok, %{third: c}}
  end

  defthen ~r/^no Engineer starts for it, and it stays in Build\z/, _, %{
    third: c,
    running: running
  } do
    assert Enum.sort(FakeAISession.starts()) == Enum.sort(running)
    refute FakeAISession.running?(c)
    assert Fake.labels(c) == []
    assert {:ok, "Build"} = Fake.column(c)
    assert StateKeeperReads.stage(c) == :build
    :ok
  end

  # Scenario: The top waiting Card starts when an Engineer ends

  defgiven ~r/^two Cards wait in Build\z/, _, %{conn: conn, card: a} do
    save(conn, %{"max_running_cards" => 1})
    drag_into_build(a)
    [b, c] = [new_card(), new_card()]
    drag_into_build(b)
    drag_into_build(c)

    # The Owner drags the later Card above the earlier one: Board order, not the Card number, sets the turn.
    Fake.set_order("Build", [a, c, b])
    reconcile()
    assert FakeAISession.starts() == [a]
    {:ok, %{higher: c, lower: b}}
  end

  defwhen ~r/^one running Engineer ends\z/, _, %{card: a} do
    :ok = FakeAISession.stop(a)
    pass(10)
    :ok
  end

  defthen ~r/^Conductor starts the Engineer of the higher Card of the Build column\z/,
          _,
          %{card: a, higher: c, lower: b} do
    assert FakeAISession.starts() == [a, c]
    assert FakeAISession.running?(c)
    refute FakeAISession.running?(b)
    pass(20)
    assert FakeAISession.starts() == [a, c]
    :ok
  end

  # Scenario: A high change failure rate lowers the limit by one, once

  defgiven ~r/^the Engineer limit is 3 and the high threshold is 25%\z/, _, %{conn: conn} do
    save(conn, %{"max_running_cards" => 3, "rate_down_above" => 25})
    :ok
  end

  defgiven ~r/^the change failure rate of the last 7 days is 40%\z/, _, _context do
    Repo.insert!(%Measure{
      period: "2026-W49",
      from: ~U[2026-11-30 00:00:00Z],
      name: "change_failure_rate",
      value: %{"v" => 0.4},
      goal: "Reliability",
      saved_at: @t0
    })

    :ok
  end

  defwhen ~r/^the Poller runs two passes\z/, _, _context do
    Phoenix.PubSub.subscribe(Conductor.PubSub, "events")
    pass(10)
    pass(20)
    :ok
  end

  defthen ~r/^the Engineer limit is 2\z/, _, _context do
    assert {:ok, %{settings: %{"max_running_cards" => 2}}} = StateKeeper.controls()
    :ok
  end

  defthen ~r/^the Owner sees one Event for the change, not one for each pass\z/, _, %{conn: conn} do
    assert_received {:event, %{from: 3, to: 2, period: "2026-W49"}}
    refute_received {:event, %{from: _from, to: _to, period: _period}}

    {:ok, view, _html} = live(conn, "/controls")
    assert has_element?(view, "#engineer-limit", "2")
    assert has_element?(view, "#limit-change", "40%")
    :ok
  end

  # Scenario: The Controls page matches its approved design
  #
  # Pending (tagged `@pending` in the feature file, so `mix test` skips it). The approved screen
  # test/visual/designs/controls.html is a form, and the TechLead decided on 2026-12-07 that this Card builds the page
  # read only: the web app has no proof of the Owner (guides/architecture/security-and-policy.md, "The API refuses a
  # browser"), so a form on the page would let any local user change the Engineer limit. The Card that adds the
  # Owner's login to the web app builds the form, and turns these steps into the visual test: Playwright snapshots of
  # the real page in each state (empty, saved, invalid, error) and of the storybook pages of its components in each
  # story state, at 1440 px and 390 px, next to the approved screen.

  defgiven ~r/^the approved design of the Controls page, and the story states of its components\z/,
           _,
           _ do
    flunk("pending: the form of the Controls page waits on the Owner's login to the web app")
  end

  defwhen ~r/^the visual test opens the Controls page in each of its states at 1440 px and 390 px\z/,
          _,
          _ do
    flunk("pending")
  end

  defthen ~r/^each picture matches its approved design, and each component matches its story states\z/,
          _,
          _ do
    flunk("pending")
  end

  defp new_card do
    card = "conductor##{System.unique_integer([:positive])}"
    Fake.add_card(card)
    card
  end

  # The Owner saves Settings through the API, as the Controls page tells the Owner to.
  defp save(conn, settings) do
    conn =
      conn
      |> as(LinuxUserHeader.owner(), nil)
      |> Plug.Conn.put_req_header("content-type", "application/json")
      |> post("/api/commands/set_setting", Jason.encode!(%{settings: settings}))

    assert %{"saved" => _saved} = json_response(conn, 200)
    :ok
  end

  # One pass of the Poller, `seconds` after @t0: the Engineers Sensor and the Clock, then each Command it picked.
  defp pass(seconds) do
    StopsPass.run(DateTime.add(@t0, seconds))
    Oban.drain_queue(queue: :default)
    :ok
  end
end
