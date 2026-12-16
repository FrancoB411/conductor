defmodule Storybook.Screen.MilestoneBar do
  # The small progress bar of a milestone row (conductor#485): no Card yet, a part done with one Card running, and
  # every Card done.
  use PhoenixStorybook.Story, :component

  def function, do: &ConductorWeb.LaneComponents.milestone_bar/1
  def layout, do: :one_column

  def variations do
    [
      %Variation{id: :empty, attributes: %{milestone: %{closed: 0, total: 0, running: 0}}},
      %Variation{id: :part, attributes: %{milestone: %{closed: 4, total: 10, running: 1}}},
      %Variation{id: :all_done, attributes: %{milestone: %{closed: 3, total: 3, running: 0}}}
    ]
  end
end
