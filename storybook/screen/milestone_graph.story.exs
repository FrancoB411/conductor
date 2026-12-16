defmodule Storybook.Screen.MilestoneGraph do
  # The dependency graph of a milestone drawer (conductor#485), from the open milestones of 2026-12-16: a Card that five
  # Cards wait on (hotspot), a Card of another milestone, a Card of no milestone, Cards of two repos, a layer of 9 Cards
  # (wide), and the picked Card outlined. Each state draws only squared lines, and the drawing of 1 to 4 Cards in a row
  # that its width holds.
  use PhoenixStorybook.Story, :component

  alias Conductor.Core.Stops
  alias ConductorWeb.Storybook.LaneSamples

  def function, do: &ConductorWeb.LaneComponents.milestone_graph/1
  # One column: each state takes the full width of the page, as in a drawer of the Progress page.
  def layout, do: :one_column

  # No side padding: the Storybook's own frame stands in for the page's gutter, as in the story of the panel.
  def container, do: ConductorWeb.Storybook.StoryBox.container("px-0! max-w-4xl")

  def variations do
    graph = fn start -> LaneSamples.milestone_row(&Stops.pill/1, start).graph end

    [
      %Variation{id: :hotspot, attributes: graph.("Franco runs")},
      %Variation{id: :other_milestone, attributes: graph.("Franco rebuilds")},
      %Variation{id: :no_milestone, attributes: graph.("Franco has every key")},
      %Variation{id: :two_repos, attributes: graph.("Franco sees")},
      %Variation{id: :wide, attributes: graph.("Each Card of a wide")},
      %Variation{
        id: :picked,
        attributes: Map.put(graph.("Franco runs"), :picked, LaneSamples.picked())
      }
    ]
  end
end
