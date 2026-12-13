defmodule Storybook.Screen.DraftChips do
  # The Draft chips of the dependency tray (conductor#453): the milestone's Cards that no Engineer works on yet, ready
  # or waiting on another Card (dashed), with the picked Card's chip outlined.
  use PhoenixStorybook.Story, :component

  alias Conductor.Core.Stops
  alias ConductorWeb.Storybook.LaneSamples

  def function, do: &ConductorWeb.LaneComponents.draft_chips/1
  # One column: each state takes the full width of the page, as on the Progress page.
  def layout, do: :one_column
  def container, do: ConductorWeb.Storybook.StoryBox.container()

  def variations do
    [
      %Variation{
        id: :few,
        attributes: chips(LaneSamples.tray(:usability, &Stops.pill/1, "Dendral-Platform#760"))
      },
      %Variation{id: :many, attributes: chips(LaneSamples.tray(:parity, &Stops.pill/1))}
    ]
  end

  defp chips(%{drafts: drafts, picked: picked}),
    do: %{ready: drafts.ready, waiting: drafts.waiting, picked: picked.id}
end
