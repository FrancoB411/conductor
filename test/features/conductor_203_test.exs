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

  # The visual test of the last scenario builds the stylesheet and runs a real browser. `{:timeout, ...}`, not
  # `timeout: ...`: Cabbage runs each module tag as a step tag, and fails on a keyword list.
  @moduletag {:timeout, :timer.minutes(10)}

  import Conductor.BoardActions, only: [drag_into_build: 1, reconcile: 0]
  import Conductor.Test.APIRequests, only: [save_settings: 2]
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest
  import ConductorWeb.DisplayLoads, only: [loaded: 1]

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.BoardActions
  alias Conductor.BrowserAssets
  alias Conductor.FakeAISession
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.Storage.Measure
  alias Conductor.Runtime.Storage.Repo
  alias Conductor.StateKeeperReads
  alias Conductor.StoryPictures
  alias ConductorWeb.ControlsPages

  @endpoint ConductorWeb.Endpoint

  # Mon 2026-12-07, 9:00 AM EST: the week 2026-W49 has ended, so its measures are the last 7 days.
  @t0 ~U[2026-12-07 14:00:00Z]

  @visual Path.expand("../visual", __DIR__)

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

    # The Owner drags the later Card above the earlier one: Board order, not the Card number, sets the turn. The Card
    # whose Engineer runs is at the bottom.
    Fake.set_order("Build", [c, b, a])
    reconcile()
    assert FakeAISession.starts() == [a]

    # A pass of the Engineers Sensor sees the Engineer run.
    pass(5)
    {:ok, %{higher: c, lower: b}}
  end

  defwhen ~r/^one running Engineer ends\z/, _, %{card: a} do
    :ok = FakeAISession.stop(a)
    pass(10)
    :ok
  end

  defthen ~r/^Conductor starts the Engineer of the higher Card of the Build column\z/,
          _,
          %{conn: conn, card: a, higher: c, lower: b} do
    assert FakeAISession.starts() == [a, c]
    assert FakeAISession.running?(c)
    refute FakeAISession.running?(b)
    pass(20)
    assert FakeAISession.starts() == [a, c]

    # The limit 1 that the Given step saved with `set_setting`, as the Owner reads it on the Controls page.
    {:ok, view, _html} = live(conn, "/controls")
    _html = loaded(view)
    assert has_element?(view, "#engineer-limit", "1")
    refute has_element?(view, "#start-values")
    :ok
  end

  # "A Card whose work goes on has an Engineer, or waits in the Build queue for one" (conductor#654): the Card of the
  # Engineer that ended waits at its Board place, behind the lower Card, and gets no Engineer past the limit.
  defthen ~r/^the Card of the ended Engineer waits in the Build queue again\z/, _, %{
    card: a,
    lower: b
  } do
    refute FakeAISession.running?(a)
    assert StateKeeperReads.stage(a) == :build
    assert {:ok, %{waiting: 2}} = StateKeeper.controls()

    assert waits?(a, "1 ahead in the build queue")
    assert waits?(b, "next")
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
    # The Board read comes first: the Engineers Sensor sends no Fact before it (conductor#689).
    reconcile()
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
    _html = loaded(view)
    assert has_element?(view, "#engineer-limit", "2")
    assert has_element?(view, "#limit-change", "40%")
    :ok
  end

  # Scenario: The Controls page matches its approved design (tagged e2e: a real browser takes the pictures)
  # The approved screen is test/visual/designs/controls.html (card 248), a form. The page is read only (the TechLead,
  # 2026-12-07): it shows the panels of the design without the form, in its own states (ConductorWeb.ControlsPages).
  # The story states of its parts are the storybook pages of storybook/screen/. The visual test snapshots both at
  # 1440 px and 390 px.

  defgiven ~r/^the approved design of the Controls page, and the story states of its components\z/,
           _,
           _context do
    design = File.read!(Path.join(@visual, "designs/controls.html"))
    states = ControlsPages.states()
    assert Enum.map(states, & &1.state) == ~w(start saved moved error)

    for %{state: state} <- states do
      design_state = ControlsPages.design_state(state)

      assert design =~ ~s(data-state="#{design_state}"),
             "the design shows the state #{design_state}"
    end

    {:ok, %{design: design}}
  end

  # The page in each state, drawn by the real LiveView, is saved with the app's stylesheet (ConductorWeb.ControlsPages);
  # test/visual/controls.spec.mjs opens each one at both widths and compares its picture with its baseline, and
  # Conductor.StoryPictures does the same for each story page of the components, once in a job.
  defwhen ~r/^the visual test opens the Controls page in each of its states at 1440 px and 390 px\z/,
          _,
          _context do
    BrowserAssets.stylesheet()
    # First the story pages: their save empties the folder that holds the pages below.
    stories = StoryPictures.run()
    %{pages: pages} = ControlsPages.save()

    # Only this file and its projects: the landing projects need the server of conductor_46_test.exs.
    {output, status} =
      System.cmd(
        "npx",
        [
          "playwright",
          "test",
          "controls.spec.mjs",
          "--project=controls-1440",
          "--project=controls-390"
        ],
        cd: @visual,
        stderr_to_stdout: true
      )

    {:ok, %{output: output, status: status, pages: pages, stories: stories}}
  end

  defthen ~r/^each picture matches its approved design, and each component matches its story states\z/,
          _,
          %{output: output, status: status, pages: pages, stories: stories, design: design} do
    StoryPictures.assert_passed(stories)
    assert status == 0, output
    assert output =~ "#{length(pages) * 2} passed", output

    # Each saved page has no form, and each page that read the Settings holds each panel of the approved design.
    panels = ["Engineers", "The limit follows the change failure rate"]
    assert Enum.all?(panels, &(design =~ &1))

    for %{state: state, file: file} <- pages do
      html = File.read!(Path.join(ControlsPages.out(), file))
      refute html =~ "<form", "#{file} has no form"

      if state != "error",
        do: assert(Enum.all?(panels, &(html =~ &1)), "#{file} shows each panel")
    end

    :ok
  end

  # True when `card` has an open `engineer-waiting` Stop with the text `place`.
  defp waits?(card, place) do
    {:ok, stops} = StateKeeper.stops_of(card)
    Enum.any?(stops, &match?(%{cause: "engineer-waiting", ended_at: nil, text: ^place}, &1))
  end

  defp new_card do
    card = "conductor##{System.unique_integer([:positive])}"
    Fake.add_card(card)
    card
  end

  # The Owner saves Settings through the API, as the Controls page tells the Owner to.
  defp save(conn, settings) do
    _saved = save_settings(conn, settings)
    :ok
  end

  # One pass of the Poller, `seconds` after @t0: the Engineers Sensor and the Clock, then each Command it picked.
  defp pass(seconds) do
    StopsPass.run(DateTime.add(@t0, seconds))
    Oban.drain_queue(queue: :default)
    :ok
  end
end
