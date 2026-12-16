defmodule Storybook.Screen.MilestonesPanel do
  # The Milestones panel of the Progress page (conductor#485): no open milestone, the open milestones of the
  # organization on 2026-12-16 in priority order, each drawer closed, and the same with the drawer of the picked Card's
  # milestone open and that Card outlined.
  use PhoenixStorybook.Story, :component

  alias Conductor.Core.Stops
  alias ConductorWeb.Storybook.LaneSamples

  def function, do: &ConductorWeb.LaneComponents.milestones_panel/1
  # One column: each state takes the full width of the page, as on the Progress page.
  def layout, do: :one_column

  # No side padding: the Storybook's own frame stands in for the page's gutter, so at 390 px the panel gets the width
  # that it gets on a phone.
  def container, do: ConductorWeb.Storybook.StoryBox.container("px-0!")

  def variations do
    rows = LaneSamples.milestone_rows(&Stops.pill/1)
    picked = Enum.find(rows, &Map.has_key?(&1.graph.nodes, LaneSamples.picked()))

    [
      %Variation{id: :empty, attributes: %{id: "milestones-empty", rows: []}},
      %Variation{id: :few, attributes: %{id: "milestones-few", rows: rows}},
      %Variation{
        id: :picked,
        attributes: %{
          id: "milestones-picked",
          rows: for(row <- rows, do: %{row | id: "picked-" <> row.id}),
          picked: LaneSamples.picked(),
          open: "picked-" <> picked.id
        }
      }
    ]
  end
end
