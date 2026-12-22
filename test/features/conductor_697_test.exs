defmodule Conductor.Features.Conductor697Test do
  # dendral/conductor#697: the lanes read the Stops of only the Cards that they show, and after the Progress page shows
  # its data, it draws the graph of each open milestone in the background, one at a time.
  #
  # Mimic, in its global mode, names each graph that the page draws, in the order of the drawings. The scenario of the
  # drawer runs one test of test/visual/progress_motion.spec.mjs in a real browser, at 1440 px and at 390 px.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper, the test GitHost and the test Engineer are named processes, and Mimic's global mode
  # replaces each function for every process.
  use Cabbage.Feature, async: false, file: "conductor-697.feature"
  use Mimic

  import ConductorWeb.DisplayLoads, only: [loaded: 1, open_drawer: 2]
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest

  alias Conductor.FullSize
  alias Conductor.Inputs.API.Queries.Lanes
  alias Conductor.MenuBrowser
  alias Conductor.MilestoneWorld
  alias Conductor.Runtime.Storage.StopReads
  alias Conductor.Scope
  alias Conductor.StepServer
  alias ConductorWeb.LaneComponents
  alias ConductorWeb.WorkBudget

  require Conductor.FullSize

  @endpoint ConductorWeb.Endpoint

  # The browser step builds the assets and runs Playwright, so it may take more than ExUnit's 60 s.
  @moduletag {:timeout, :timer.minutes(8)}

  # Mon 2026-12-07, 10:00 AM EST.
  @t0 ~U[2026-12-07 15:00:00Z]

  setup :set_mimic_global

  # The full-size data: 5 running Engineers, 12 open and 30 Shipped milestones, and 1,000 ended Card runs.
  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    FullSize.start(@t0)
  end

  # Scenario: The page loads while Engineers work

  defgiven ~r/^the data of 1,000 Card runs and running Engineers\z/, _, _ do
    assert length(FullSize.running()) == 5
    :ok
  end

  defwhen ~r/^the Owner opens the Progress page\z/, _, _ do
    {:ok, view, _html} = live(build_conn(), "/progress")
    _html = loaded(view)
    {:ok, %{view: view}}
  end

  defthen ~r/^the page shows all its data within its work budget\z/, _, %{view: view} do
    refute has_element?(view, "section[aria-busy]")

    for card <- FullSize.running(),
        do: assert(has_element?(view, "#lanes-stack-" <> String.replace(card, "#", "-")))

    works = WorkBudget.page_works(["/progress"], WorkBudget.default(:page))
    assert WorkBudget.over(works) == []
    :ok
  end

  defthen ~r/^the read of the lanes reads only the Stops of the Cards that it shows\z/, _, _ do
    {{:ok, %{lanes: lanes}}, read} =
      StopReads.during(fn -> Lanes.run(Scope.for_account("owner", :owner)) end)

    assert Enum.map(lanes, & &1.card) == FullSize.running()
    assert read -- FullSize.running() == []
    :ok
  end

  # Scenario: The graphs load in the background

  defgiven ~r/^a Progress page that shows its data\z/, _, _ do
    # A Card of the last open milestone runs, so its milestone is in play.
    [running | _] = FullSize.running()

    milestones =
      for milestone <- MilestoneWorld.full_size(@t0) do
        with {12, title, cards} <- milestone, do: {12, title, Map.put(cards, running, {true, []})}
      end

    MilestoneWorld.record(milestones)
    note_drawings()
    {:ok, view, _html} = live(build_conn(), "/progress")
    {:ok, %{view: view, in_play: running}}
  end

  defwhen ~r/^the Owner opens no drawer\z/, _, %{view: view} do
    _html = loaded(view)
    :ok
  end

  defthen ~r/^the page draws the graph of each open milestone in the background\z/, _, %{
    view: view
  } do
    refute has_element?(view, "#milestones [data-graph-pending]")

    for row <- 1..12,
        do: assert(has_element?(view, ~s(#milestone-#{row} [data-columns="1"])))

    # One at a time: each drawing ended before the next one started.
    {starts, drawn} = drawings()
    assert starts == List.duplicate([:started, :ended], 12) |> List.flatten()
    {:ok, %{drawn: drawn}}
  end

  defthen ~r/^the milestones of the Cards in play come first\z/, _, %{
    drawn: [first | rest],
    in_play: card
  } do
    assert card in first
    # Then the other milestones, in the order of the panel.
    assert Enum.map(rest, &hd/1) == for(m <- 1..11, do: "conductor##{60_000 + m * 10 + 1}")
    :ok
  end

  # Scenario: The Owner opens a drawer after the graphs are ready

  defgiven ~r/^a Progress page whose background drawing ended\z/, _, _ do
    # The spec waits for the end of the background drawing in the browser.
    {:ok, %{url: MenuBrowser.serve(), env: [{"STEP_URL", StepServer.serve(%{})}]}}
  end

  defwhen ~r/^the Owner opens the drawer of an open milestone\z/, _, _ do
    :ok
  end

  defthen ~r/^the drawer opens with its graph and its animation\z/, _, %{url: url, env: env} do
    MenuBrowser.run(
      "progress_motion.spec.mjs",
      url,
      "a drawer opens with its graph",
      ["progress-motion", "progress-motion-390"],
      env
    )
  end

  defthen ~r/^it shows no skeleton\z/, _, _ do
    # The spec of the step above checks that no frame of the open drawer shows a skeleton.
    :ok
  end

  # Scenario: A Shipped milestone stays quiet

  defgiven ~r/^a Progress page with Shipped milestones\z/, _, _ do
    note_drawings()
    {:ok, view, _html} = live(build_conn(), "/progress")
    {:ok, %{view: view}}
  end

  defwhen ~r/^the page loads\z/, _, %{view: view} do
    _html = loaded(view)
    :ok
  end

  defthen ~r/^the page draws no graph of a Shipped milestone before the Owner opens its drawer\z/,
          _,
          %{view: view} do
    for row <- 1..30, do: assert(has_element?(view, "#shipped-#{row} [data-graph-pending]"))
    {_starts, drawn} = drawings()
    assert length(drawn) == 12

    _html = open_drawer(view, "shipped-1")
    refute has_element?(view, "#shipped-1 [data-graph-pending]")
    assert has_element?(view, "#shipped-2 [data-graph-pending]")
    assert {[:started, :ended], [_shipped]} = drawings()
    :ok
  end

  # Each drawing of a graph tells the test its start, with the Cards of the graph, and its end.
  defp note_drawings do
    test = self()

    stub(LaneComponents, :graph_layouts, fn graph ->
      send(test, {:drawing, :started, Enum.sort(graph.order)})
      layouts = call_original(LaneComponents, :graph_layouts, [graph])
      send(test, {:drawing, :ended, nil})
      layouts
    end)
  end

  # The starts and ends of the drawings since the last call, in order, and the Cards of each graph drawn.
  defp drawings(noted \\ []) do
    receive do
      {:drawing, step, cards} -> drawings([{step, cards} | noted])
    after
      0 ->
        noted = Enum.reverse(noted)
        {Enum.map(noted, &elem(&1, 0)), for({:started, cards} <- noted, do: cards)}
    end
  end
end
