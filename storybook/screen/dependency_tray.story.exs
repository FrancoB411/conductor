defmodule Storybook.Screen.DependencyTray do
  # The tray under the Engineer Card on top (conductor#485): one muted link, "Milestone 2: <name> ›", that opens the
  # drawer of the Card's milestone; and the empty tray of a Card in no open milestone: no link and no text.
  use PhoenixStorybook.Story, :component

  alias ConductorWeb.Storybook.LaneSamples

  def function, do: &ConductorWeb.LaneComponents.dependency_tray/1
  # One column: each state takes the full width of the page, as on the Progress page.
  def layout, do: :one_column
  def container, do: ConductorWeb.Storybook.StoryBox.container("px-0!")

  def variations do
    [
      %Variation{id: :milestone_link, attributes: LaneSamples.tray(:milestone_link)},
      %Variation{id: :no_milestone, attributes: LaneSamples.tray(:no_milestone)}
    ]
  end
end
