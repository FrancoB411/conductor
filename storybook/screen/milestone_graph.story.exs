defmodule Storybook.Screen.MilestoneGraph do
  # The milestone graph of the dependency tray (conductor#476): every Card of the picked Card's milestone, open and
  # closed, and every chain ends in the milestone node with its count. The state usability is the platform's Usability
  # milestone, with a blocker of another milestone; parity is the Feature parity milestone, with its done Cards.
  use PhoenixStorybook.Story, :component

  alias Conductor.Core.Stops
  alias ConductorWeb.Storybook.LaneSamples

  def function, do: &ConductorWeb.LaneComponents.milestone_graph/1
  # One column: each state takes the full width of the page, as in the tray of the Progress page.
  def layout, do: :one_column

  # No side padding: the Storybook's own frame stands in for the page's gutter, as in the story of the tray.
  def container, do: ConductorWeb.Storybook.StoryBox.container("px-0!")

  def variations do
    [
      %Variation{
        id: :usability,
        attributes: LaneSamples.milestone_graph(:usability, &Stops.pill/1)
      },
      %Variation{id: :parity, attributes: LaneSamples.milestone_graph(:parity, &Stops.pill/1)}
    ]
  end
end
