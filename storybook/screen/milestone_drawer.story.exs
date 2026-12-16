defmodule Storybook.Screen.MilestoneDrawer do
  # A drawer of the Milestones panel (conductor#485): closed, as the page loads it, and open with its graph; a
  # milestone of no Card, of one Card, of Cards all done, of no Card done, and of a long name, which wraps.
  use PhoenixStorybook.Story, :component

  alias Conductor.Core.Stops
  alias ConductorWeb.Storybook.LaneSamples

  def function, do: &ConductorWeb.LaneComponents.milestone_drawer/1
  # One column: each state takes the full width of the page, as on the Progress page.
  def layout, do: :one_column
  def container, do: ConductorWeb.Storybook.StoryBox.container("px-0!")

  def variations do
    [
      %Variation{id: :closed, attributes: drawer(:closed, "Franco runs", false)},
      %Variation{id: :open, attributes: drawer(:open, "Franco runs", true)},
      %Variation{id: :no_cards, attributes: drawer(:no_cards, "A milestone with no Card", true)},
      %Variation{id: :one_card, attributes: drawer(:one_card, "Conductor shows", true)},
      %Variation{id: :all_done, attributes: drawer(:all_done, "Every Card", true)},
      %Variation{id: :none_done, attributes: drawer(:none_done, "Each Card of a wide", true)},
      %Variation{id: :long_name, attributes: drawer(:long_name, "Franco opens any Card", true)}
    ]
  end

  # The row of the milestone whose title starts with `start`, with an element id of its own state.
  defp drawer(id, start, open),
    do: %{
      row: %{LaneSamples.milestone_row(&Stops.pill/1, start) | id: "drawer-#{id}"},
      open: open
    }
end
