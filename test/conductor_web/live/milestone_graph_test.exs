defmodule ConductorWeb.MilestoneGraphTest do
  @moduledoc """
  Keeps the rule of card 483: the milestone is the Epic, and its node ends every chain
  (docs/decisions/20261212224205-the-milestone-is-the-epic.md). A milestone holds its Cards from every repo, so
  `ConductorWeb.MilestoneGraph` gives each Card a path to the one milestone node, for Cards of two repos.
  """

  use ExUnit.Case, async: true

  import ConductorWeb.MilestonePaths

  alias ConductorWeb.MilestoneGraph

  # One milestone of Dendral-Platform and dendral-dashboard: dendral-dashboard#240 waits on Dendral-Platform#900,
  # dendral-dashboard#241 waits on #240, Dendral-Platform#902 is closed, and dendral-dashboard#242 has no link. The
  # Card of another milestone, conductor#483, holds up Dendral-Platform#901.
  @held %{
    "Dendral-Platform#900" => %{title: "Disk", open: true, blockers: []},
    "Dendral-Platform#901" => %{title: "Memory", open: true, blockers: ["conductor#483"]},
    "Dendral-Platform#902" => %{title: "CPU", open: false, blockers: []},
    "dendral-dashboard#240" => %{title: "Monitor", open: true, blockers: ["Dendral-Platform#900"]},
    "dendral-dashboard#241" => %{title: "Alerts", open: true, blockers: ["dendral-dashboard#240"]},
    "dendral-dashboard#242" => %{title: "Capacity", open: true, blockers: []}
  }

  @context %{
    milestone: %{name: "Monitor", closed: 1, total: 6},
    running: %{},
    number: &Function.identity/1,
    draft: {"Draft", :idle},
    done: {"Done", :done},
    other_blockers: %{"conductor#483" => %{title: "Milestones", milestone: "Conductor shows"}},
    places: %{"Monitor" => 1, "Conductor shows" => 2}
  }

  test "each Card of two repos has a path to the one milestone node" do
    graph = MilestoneGraph.of(@held, @context)

    assert Enum.sort(Map.keys(graph.nodes)) == Enum.sort(["conductor#483" | Map.keys(@held)])

    assert_ends_in_milestone(graph)
  end

  test "a Card of either repo that no Card of the milestone waits on ends its chain in the milestone node" do
    graph = MilestoneGraph.of(@held, @context)

    ends = for {from, :milestone} <- graph.edges, do: from

    assert Enum.sort(ends) ==
             [
               "Dendral-Platform#901",
               "Dendral-Platform#902",
               "dendral-dashboard#241",
               "dendral-dashboard#242"
             ]

    # A Card of the milestone in another repo is no Card outside it; only the Card of another milestone is.
    for {card, node} <- graph.nodes, card != "conductor#483", do: assert(node.other == nil)
    assert graph.nodes["conductor#483"].other == "Milestone 2"
  end

  # conductor#485: the state of each node, and the reason line of a Card that two or more Cards wait on.
  test "each node has its state, a Card of another milestone names its place, and a hotspot says how many wait on it" do
    held =
      Map.put(@held, "dendral-dashboard#243", %{
        title: "Disk alerts",
        open: true,
        blockers: ["Dendral-Platform#900"]
      })

    context = %{@context | running: %{"dendral-dashboard#240" => {"Working", :moving}}}
    graph = MilestoneGraph.of(held, context)

    assert graph.nodes["dendral-dashboard#240"].state == :running
    assert graph.nodes["dendral-dashboard#240"].pill == {"Working", :moving}
    assert graph.nodes["dendral-dashboard#241"].state == :draft
    assert graph.nodes["Dendral-Platform#902"].state == :done
    assert graph.nodes["conductor#483"].state == :other

    assert graph.nodes["Dendral-Platform#900"].why == "2 Cards wait on it"

    assert for({card, %{why: why}} <- graph.nodes, why != nil, do: card) == [
             "Dendral-Platform#900"
           ]

    # A Card of a milestone that the panel does not show names it by its title; a Card of no milestone names none.
    other = %{"conductor#483" => %{title: "Milestones", milestone: "Closed work"}}

    assert MilestoneGraph.of(held, %{context | other_blockers: other}).nodes["conductor#483"].other ==
             "Closed work"

    none = %{"conductor#483" => %{title: "Milestones", milestone: nil}}

    assert MilestoneGraph.of(held, %{context | other_blockers: none}).nodes["conductor#483"].other ==
             nil
  end

  # conductor#569: Draft and Pending Cards look different in each graph. The Sensor gives the Board column of each Card;
  # the graph decides the state.
  test "a closed Card is done, a running Card runs, an open Card in Build or Review is Pending, and any other is a Draft" do
    held = %{
      "conductor#1" => %{title: "Closed", open: false, blockers: [], column: nil},
      "conductor#2" => %{title: "Runs", open: true, blockers: [], column: "Build"},
      "conductor#3" => %{
        title: "Waits for an Engineer",
        open: true,
        blockers: [],
        column: "Build"
      },
      "conductor#4" => %{title: "In review", open: true, blockers: [], column: "Review"},
      "conductor#5" => %{title: "Draft", open: true, blockers: [], column: "Draft"},
      "conductor#6" => %{title: "Off the Board", open: true, blockers: [], column: nil},
      "conductor#7" => %{title: "Read before the column", open: true, blockers: []}
    }

    nodes =
      MilestoneGraph.of(held, %{@context | running: %{"conductor#2" => {"Working", :moving}}}).nodes

    assert Map.new(nodes, fn {card, node} -> {card, {node.state, node.pill}} end) == %{
             "conductor#1" => {:done, {"Done", :done}},
             "conductor#2" => {:running, {"Working", :moving}},
             "conductor#3" => {:pending, {"Pending", :open}},
             "conductor#4" => {:pending, {"Pending", :open}},
             "conductor#5" => {:draft, {"Draft", :idle}},
             "conductor#6" => {:draft, {"Draft", :idle}},
             "conductor#7" => {:draft, {"Draft", :idle}}
           }
  end
end
