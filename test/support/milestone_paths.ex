defmodule ConductorWeb.MilestonePaths do
  @moduledoc """
  The check of the rule "the milestone is the Epic, and its node ends every chain"
  (docs/decisions/20261212224205-the-milestone-is-the-epic.md), for the tests of a milestone graph
  (`ConductorWeb.MilestoneGraph.of/2`, conductor#476, conductor#483).
  """

  import ExUnit.Assertions

  @doc """
  Asserts that the graph's one final node is the milestone, never a Card, and that every Card has a path to it.
  """
  @spec assert_ends_in_milestone(%{nodes: map(), edges: [{term(), term()}]}) :: :ok
  def assert_ends_in_milestone(graph) do
    sources = for {from, _to} <- graph.edges, uniq: true, do: from
    assert Enum.uniq([:milestone | Map.keys(graph.nodes)]) -- sources == [:milestone]
    refute Map.has_key?(graph.nodes, :milestone)

    for card <- Map.keys(graph.nodes),
        do:
          assert(
            reaches?(graph.edges, card, :milestone),
            "#{card} has a path to the milestone node"
          )

    :ok
  end

  defp reaches?(_edges, to, to), do: true

  defp reaches?(edges, from, to),
    do: Enum.any?(for({^from, next} <- edges, do: next), &reaches?(edges, &1, to))
end
