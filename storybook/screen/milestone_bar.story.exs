defmodule Storybook.Screen.MilestoneBar do
  # The small progress bar of a milestone row (conductor#485): no Card yet, a part done with one Card running, and
  # every Card done, and a shipped milestone.
  use PhoenixStorybook.Story, :component

  def function, do: &ConductorWeb.LaneComponents.milestone_bar/1
  def layout, do: :one_column

  def variations do
    [
      %Variation{id: :empty, attributes: %{milestone: %{closed: 0, total: 0, running: 0}}},
      %Variation{id: :part, attributes: %{milestone: %{closed: 4, total: 10, running: 1}}},
      %Variation{id: :all_done, attributes: %{milestone: %{closed: 3, total: 3, running: 0}}},
      # A shipped milestone (conductor#667): its done part in the dark muted green of the Shipped panel.
      %Variation{
        id: :shipped,
        attributes: %{milestone: %{closed: 3, total: 3, running: 0}, shipped: true}
      }
    ]
  end
end
