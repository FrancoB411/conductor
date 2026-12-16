defmodule Conductor.Inputs.Sensors.GitHostMilestoneGraphTest do
  @moduledoc """
  The test of card 476: the dependency tray of the Progress page draws the whole milestone of the Card on top, and
  every chain ends in one final node, the milestone itself, with its count (`ConductorWeb.ProgressRows.tray/2`, its
  `graph`).

  It keeps two rules of the Card:

  - The milestone is the Epic, and no Epic Card exists (docs/decisions/20261212224205-the-milestone-is-the-epic.md):
    the tray's final node is the milestone, never a Card.
  - The Sensor reads with a stated bound (`DependencyReader` moduledoc, "Bound"): one read of each milestone's Cards per
    pass, and one dependency list of each Card of those milestones, each Card once. The Fake GitHost counts each read.
  """

  # Not async: the StateKeeper and the test GitHost are named processes, and the test names the roadmap milestone in
  # the app's config.
  use ExUnit.Case, async: false

  import Phoenix.LiveViewTest, only: [render_component: 2]

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.Inputs.Sensors.GitHost, as: GitHostSensor
  alias Conductor.Runtime.StateKeeper
  alias ConductorWeb.LaneComponents
  alias ConductorWeb.ProgressRows
  alias ConductorWeb.TrayRead

  @now ~U[2026-12-15 15:00:00Z]

  # The milestone "Ship the graph" of conductor: 5 open Cards and 3 closed ones. A (#501) is on top; B (#502) is on the
  # Board too; C (#503) waits on B; #506 and #507 are open and off the Board; #505 waits on #504; #504, #505 and #508
  # are closed. B waits on a Card of another milestone of another repo, Dendral-Platform#900.
  @a "conductor#501"
  @b "conductor#502"
  @c "conductor#503"
  @open [@a, @b, @c, "conductor#506", "conductor#507"]
  @closed ["conductor#504", "conductor#505", "conductor#508"]
  @stranger "Dendral-Platform#900"

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    :ok = Supervisor.terminate_child(Conductor.WorkSupervisor, StateKeeper)
    {:ok, _pid} = Supervisor.restart_child(Conductor.WorkSupervisor, StateKeeper)
    start_supervised!(Fake)

    saved = Application.get_env(:conductor, :roadmap)

    # The roadmap milestone holds no Card here: this test reads the milestone of the Board Cards only.
    Application.put_env(:conductor, :roadmap,
      repo: "conductor",
      milestone: "Roadmap",
      branch: "roadmap-graph",
      path: "ROADMAP-GRAPH.md"
    )

    on_exit(fn -> Application.put_env(:conductor, :roadmap, saved) end)

    for card <- @open ++ @closed, do: Fake.add_card(card)
    Fake.move(@a, "Build")
    for card <- @open -- [@a, @b], do: Fake.take_off_board(card)
    for card <- @closed, do: Fake.close(card)

    Fake.link_blocker(@c, @b)
    Fake.link_blocker("conductor#505", "conductor#504")
    Fake.link_blocker(@b, @stranger)

    Fake.add_milestone("conductor", 30, "", @open ++ @closed)
    Fake.name_milestone("conductor", 30, "Ship the graph")

    Fake.add_card(@stranger)
    Fake.take_off_board(@stranger)
    Fake.add_milestone("Dendral-Platform", 7, "", [@stranger])
    Fake.name_milestone("Dendral-Platform", 7, "Platform runs alone")
    :ok
  end

  # Scenario: Every chain ends in the milestone
  test "the tray draws every Card of the milestone, and each chain ends in the milestone node" do
    graph = tray_graph()

    assert Map.keys(graph.nodes) |> Enum.sort() ==
             Enum.sort(@open ++ @closed ++ [@stranger])

    # An edge for each dependency: from the Card waited on to the Card that waits.
    assert {@b, @c} in graph.edges
    assert {"conductor#504", "conductor#505"} in graph.edges
    assert {@stranger, @b} in graph.edges

    # An edge to the milestone node from each Card of the milestone that no Card of the milestone waits on.
    ends = for {from, :milestone} <- graph.edges, do: from

    assert Enum.sort(ends) ==
             Enum.sort([
               @a,
               @c,
               "conductor#505",
               "conductor#506",
               "conductor#507",
               "conductor#508"
             ])

    # The Card on top is marked.
    assert graph.nodes[@a].picked
    refute graph.nodes[@b].picked
  end

  # Rule: the milestone is the Epic, and no Epic Card exists. The tray's final node is the milestone, never a Card.
  test "the tray's final node is the milestone, never a Card, and every Card has a path to it" do
    graph = tray_graph()

    sources = for {from, _to} <- graph.edges, uniq: true, do: from
    sinks = Enum.uniq([:milestone | Map.keys(graph.nodes)]) -- sources
    assert sinks == [:milestone]
    refute Map.has_key?(graph.nodes, :milestone)

    for card <- Map.keys(graph.nodes) do
      assert reaches?(graph.edges, card, :milestone), "#{card} has a path to the milestone node"
    end
  end

  # Scenario: The milestone node shows progress
  test "the milestone node reads 3 of 8 done, and the closed Cards show as done" do
    graph = tray_graph()

    assert %{name: "Ship the graph", closed: 3, total: 8} = graph.milestone

    for card <- @closed, do: assert(graph.nodes[card].done, "#{card} shows as done")
    for card <- @open, do: refute(graph.nodes[card].done, "#{card} shows as open")

    doc = LazyHTML.from_fragment(render_component(&LaneComponents.dependency_tray/1, tray()))

    # The tray draws the graph across on a wide screen (no level holds more than 8 Cards) and down on a phone: each
    # drawing holds the whole graph.
    for direction <- ["across", "down"] do
      drawing = LazyHTML.query(doc, "[data-milestone-graph] svg[data-layout=#{direction}]")
      [node] = drawing |> LazyHTML.query("[data-milestone-node]") |> Enum.to_list()
      assert LazyHTML.text(node) =~ "Ship the graph"
      assert LazyHTML.text(node) =~ "3 of 8 done"

      assert drawing |> LazyHTML.query("[data-graph-node]") |> Enum.count() == 9
      assert drawing |> LazyHTML.query("[data-graph-node][data-done]") |> Enum.count() == 3
      assert drawing |> LazyHTML.query("[data-graph-edge]") |> Enum.count() == length(graph.edges)
    end
  end

  # Scenario: A blocker in another milestone
  test "a blocker in another milestone shows outside the milestone with its own milestone's name" do
    graph = tray_graph()

    assert graph.nodes[@stranger].other == "Platform runs alone"
    refute {@stranger, :milestone} in graph.edges
    assert graph.nodes[@b].other == nil
  end

  # Rule: the Sensor reads with a stated bound.
  test "two Board Cards of one milestone: one read of the milestone's Cards per pass, each Card's blockers once" do
    :ok = GitHostSensor.read_dependencies()

    # A and B are on the Board, both of "Ship the graph": one list of its Cards. The roadmap milestone holds no Board
    # Card, so the Sensor lists none of its Cards but its open ones, as before.
    assert Fake.reads(:milestone_cards) == 1

    # One dependency list of each of the 8 Cards of the milestone; the Card of the other milestone is read through B.
    assert Fake.reads(:blockers) == 8

    :ok = GitHostSensor.read_dependencies()
    assert Fake.reads(:milestone_cards) == 2
    assert Fake.reads(:blockers) == 16
  end

  defp tray_graph, do: tray().graph

  # The Sensor reads the Fake GitHost, and the Progress page shows the Lane of A on top.
  defp tray do
    :ok = GitHostSensor.read_dependencies()
    {:ok, roadmap} = StateKeeper.roadmap()
    roadmap |> TrayRead.show([@a], @now) |> ProgressRows.tray(@a)
  end

  defp reaches?(_edges, to, to), do: true

  defp reaches?(edges, from, to),
    do: Enum.any?(for({^from, next} <- edges, do: next), &reaches?(edges, &1, to))
end
