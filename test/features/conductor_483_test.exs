defmodule Conductor.Features.Conductor483Test do
  # dendral/conductor#483: a milestone holds its Cards from every repo. Conductor keys a milestone by its title in the
  # organization, so each repo's milestone of one title joins one milestone, and its graph in the Milestones panel of
  # the Progress page shows the Cards of every repo, each chain ending in the one milestone node.
  #
  # The real GitHost Sensor reads the Fake GitHost (`Sensors.GitHost.read_dependencies/0`), the StateKeeper keeps the
  # `Dependencies` Fact, and the Progress page builds the tray of a running Card (`ConductorWeb.ProgressRows.tray/2`),
  # as in test/conductor/inputs/sensors/git_host_milestone_graph_test.exs.
  #
  # It keeps the rule "Cards link across repos" (conductor#465): the fixture holds one milestone title in two repos.
  # Its last test reads a fixture shaped like Gitea's data of 2026-12-15: 24 open Cards, 0 to 2 links each, and 6
  # milestones.
  #
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper and the test GitHost are named processes, and the test names the roadmap milestone in
  # the app's config.
  use Cabbage.Feature, async: false, file: "conductor-483.feature"

  import ConductorWeb.MilestonePaths
  import Phoenix.LiveViewTest, only: [render_component: 2]

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.Inputs.Sensors.GitHost, as: GitHostSensor
  alias Conductor.Runtime.StateKeeper
  alias ConductorWeb.LaneComponents
  alias ConductorWeb.ProgressRows
  alias ConductorWeb.TrayRead

  @now ~U[2026-12-16 15:00:00Z]

  @monitor "Franco sees the platform's health and capacity in Monitor"

  # The milestone @monitor in Dendral-Platform (its id 20) and in dendral-dashboard (its id 3). dendral-dashboard#240
  # waits on Dendral-Platform#900; dendral-dashboard#241 waits on #240; dendral-dashboard#242 has no link.
  # Dendral-Platform#902 is closed.
  @platform_cards ["Dendral-Platform#900", "Dendral-Platform#901", "Dendral-Platform#902"]
  @dashboard_cards ["dendral-dashboard#240", "dendral-dashboard#241", "dendral-dashboard#242"]
  @picked "dendral-dashboard#240"
  @alone "dendral-dashboard#242"

  # The other five milestones of the fixture shaped like real data: each `{title, [{repo, id, cards}]}`.
  @others [
    {"Conductor shows the true state of every Card and every change",
     [{"conductor", 12, ~w(conductor#483 conductor#484 conductor#485 conductor#486)}]},
    {"Each repo holds one concern",
     [{"conductor", 13, ~w(conductor#490 conductor#491)}, {"memory", 4, ~w(memory#30 memory#31)}]},
    {"Memory remembers each session", [{"memory", 5, ~w(memory#40 memory#41 memory#42)}]},
    {"Franco reaches everything from anywhere",
     [
       {"Dendral-Platform", 12,
        ~w(Dendral-Platform#802 Dendral-Platform#804 Dendral-Platform#805)}
     ]},
    {"The harness runs each Engineer alone",
     [{"harness", 2, ~w(harness#10 harness#11 harness#12 harness#13 harness#14)}]}
  ]

  # The links of the fixture: each `{card, blocker}`. One link crosses repos inside a milestone (memory#31 waits on
  # conductor#490), and one crosses milestones (harness#12 waits on conductor#483).
  @other_links [
    {"conductor#484", "conductor#483"},
    {"conductor#485", "conductor#483"},
    {"conductor#485", "conductor#484"},
    {"memory#31", "memory#30"},
    {"memory#31", "conductor#490"},
    {"memory#41", "memory#40"},
    {"Dendral-Platform#804", "Dendral-Platform#802"},
    {"Dendral-Platform#805", "Dendral-Platform#802"},
    {"harness#11", "harness#10"},
    {"harness#12", "conductor#483"}
  ]

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    :ok = Supervisor.terminate_child(Conductor.WorkSupervisor, StateKeeper)
    {:ok, _pid} = Supervisor.restart_child(Conductor.WorkSupervisor, StateKeeper)
    start_supervised!(Fake)

    saved = Application.get_env(:conductor, :roadmap)

    Application.put_env(:conductor, :roadmap,
      repo: "conductor",
      milestone: "Roadmap",
      branch: "roadmap-graph",
      path: "ROADMAP-GRAPH.md"
    )

    on_exit(fn -> Application.put_env(:conductor, :roadmap, saved) end)
    :ok
  end

  # Scenario: A Card in another repo

  defgiven ~r/^the milestone "(?<title>[^"]+)" in Dendral-Platform\z/, %{title: title}, _ do
    for card <- @platform_cards, do: Fake.add_card(card)
    Fake.add_milestone("Dendral-Platform", 20, "", @platform_cards)
    Fake.name_milestone("Dendral-Platform", 20, title)
    Fake.close("Dendral-Platform#902")
    Fake.link_blocker("Dendral-Platform#901", "Dendral-Platform#900")
    Fake.link_blocker("Dendral-Platform#901", "Dendral-Platform#902")
    {:ok, %{title: title}}
  end

  defgiven ~r/^a milestone of the same title in dendral-dashboard that holds dendral-dashboard#240\z/,
           _,
           %{title: title} do
    dashboard_milestone(title)
    :ok
  end

  defwhen ~r/^Franco opens the tray of dendral-dashboard#240\z/, _, _ do
    {:ok, %{row: row(@picked)}}
  end

  defthen ~r/^its graph shows the Cards of both repos and ends in one milestone node\z/, _, %{
    row: row
  } do
    graph = row.graph

    assert Enum.sort(Map.keys(graph.nodes)) == Enum.sort(@platform_cards ++ @dashboard_cards)
    # No Card of the milestone is outside it, though it lives in another repo.
    for {_card, node} <- graph.nodes, do: assert(node.other == nil)
    assert {"Dendral-Platform#900", @picked} in graph.edges

    # One milestone, counted over both repos: 1 of 6 done.
    assert %{name: @monitor, closed: 1, total: 6} = row
    assert_ends_in_milestone(graph)

    # Its drawer in the Milestones panel (conductor#485) counts both repos, and each drawing ends in one node.
    doc = LazyHTML.from_fragment(render_component(&LaneComponents.milestone_drawer/1, row: row))

    assert doc |> LazyHTML.query("summary [data-count]") |> LazyHTML.text() |> String.trim() ==
             "1/6"

    assert doc |> LazyHTML.query("[data-columns] [data-milestone-node]") |> Enum.count() == 4
    :ok
  end

  # Scenario: A Card with no link

  defgiven ~r/^a Card of the milestone that waits on no Card and that no Card waits on\z/, _, _ do
    for card <- @platform_cards, do: Fake.add_card(card)
    Fake.add_milestone("Dendral-Platform", 20, "", @platform_cards)
    Fake.name_milestone("Dendral-Platform", 20, @monitor)
    dashboard_milestone(@monitor)
    :ok
  end

  defwhen ~r/^Franco opens the milestone's graph\z/, _, _ do
    {:ok, %{graph: row(@picked).graph}}
  end

  defthen ~r/^that Card links straight to the milestone node\z/, _, %{graph: graph} do
    assert Map.has_key?(graph.nodes, @alone)
    assert for({@alone, to} <- graph.edges, do: to) == [:milestone]
    assert for({from, @alone} <- graph.edges, do: from) == []
    :ok
  end

  # Success Criteria, Code/technical: a fixture shaped like today's real data. Rule: Cards link across repos.
  test "with 24 open Cards in 6 milestones, each milestone graph shows all its Cards from every repo" do
    monitor_fixture()

    for {_title, held} <- @others, {repo, id, cards} <- held do
      for card <- cards, do: Fake.add_card(card)
      Fake.add_milestone(repo, id, "", cards)
    end

    for {title, held} <- @others,
        {repo, id, _cards} <- held,
        do: Fake.name_milestone(repo, id, title)

    for {card, blocker} <- @other_links, do: Fake.link_blocker(card, blocker)

    open = (@platform_cards -- ["Dendral-Platform#902"]) ++ @dashboard_cards
    others = for {_title, held} <- @others, {_repo, _id, cards} <- held, card <- cards, do: card
    assert length(open ++ others) == 24

    milestones = [{@monitor, @platform_cards ++ @dashboard_cards} | joined(@others)]
    assert length(milestones) == 6

    :ok = GitHostSensor.read_dependencies()
    {:ok, roadmap} = StateKeeper.roadmap()

    for {title, cards} <- milestones do
      # The Card on top is the first Card of the milestone's last repo: for a milestone of two repos, a Card of the
      # second repo still shows the Cards of the first.
      picked = List.last(cards)

      row = roadmap |> TrayRead.show([picked], @now) |> own_row(picked)
      graph = row.graph

      own = for {card, %{state: state}} <- graph.nodes, state != :other, do: card
      assert Enum.sort(own) == Enum.sort(cards), "the graph of #{title} shows all its Cards"
      assert row.name == title
      assert row.total == length(cards)
      assert_ends_in_milestone(graph)
    end

    # The open Card of another milestone that harness#12 waits on shows outside the milestone, with the place of its
    # milestone in the Milestones panel (conductor#485).
    data = TrayRead.show(roadmap, ["harness#12"], @now)
    graph = own_row(data, "harness#12").graph

    conductor =
      Enum.find(
        data.milestones,
        &(&1.name == "Conductor shows the true state of every Card and every change")
      )

    assert graph.nodes["conductor#483"].other == "Milestone #{conductor.place}"
  end

  defp monitor_fixture do
    for card <- @platform_cards, do: Fake.add_card(card)
    Fake.add_milestone("Dendral-Platform", 20, "", @platform_cards)
    Fake.name_milestone("Dendral-Platform", 20, @monitor)
    Fake.close("Dendral-Platform#902")
    Fake.link_blocker("Dendral-Platform#901", "Dendral-Platform#900")
    dashboard_milestone(@monitor)
  end

  # dendral-dashboard's milestone of `title`: #240 waits on Dendral-Platform#900, #241 waits on #240, #242 has no link.
  defp dashboard_milestone(title) do
    for card <- @dashboard_cards, do: Fake.add_card(card)
    Fake.add_milestone("dendral-dashboard", 3, "", @dashboard_cards)
    Fake.name_milestone("dendral-dashboard", 3, title)
    Fake.link_blocker(@picked, "Dendral-Platform#900")
    Fake.link_blocker("dendral-dashboard#241", @picked)
  end

  # Each milestone of `others` with the Cards of all its repos, the Cards of its last repo last.
  defp joined(others),
    do: for({title, held} <- others, do: {title, Enum.flat_map(held, &elem(&1, 2))})

  # The Sensor reads the Fake GitHost, and the Progress page shows the Lane of `card` on top: the row of its milestone
  # in the Milestones panel (conductor#485).
  defp row(card) do
    :ok = GitHostSensor.read_dependencies()
    {:ok, roadmap} = StateKeeper.roadmap()
    roadmap |> TrayRead.show([card], @now) |> own_row(card)
  end

  # The row of the panel of the milestone that holds `card`, as the tray of `card` names it.
  defp own_row(data, card) do
    %{milestone: %{drawer: drawer}} = ProgressRows.tray(data, card)
    Enum.find(data.milestones, &(&1.id == drawer))
  end
end
