defmodule Storybook.Screen.EngineersPanel do
  # The Engineers panel of the Progress page (conductor#453, trimmed by conductor#485): no Engineer runs ("No cards in
  # development"), and the two data sets of the approved mockup, each with its stack and the tray of its top card, which
  # links to the drawer of its milestone; and the skeleton of the panel while the page loads (conductor#603).
  use PhoenixStorybook.Story, :component

  alias Conductor.Core.Stops
  alias ConductorWeb.Storybook.LaneSamples

  def function, do: &ConductorWeb.LaneComponents.engineers_panel/1
  # One column: each state takes the full width of the page, as on the Progress page.
  def layout, do: :one_column

  # No side padding: the Storybook's own frame stands in for the page's gutter, so at 390 px the panel gets the width
  # that it gets on a phone, as in the mockup's phone frame.
  def container, do: ConductorWeb.Storybook.StoryBox.container("px-0!")

  def variations do
    [
      %Variation{id: :empty, attributes: %{lanes: []}},
      %Variation{id: :usability, attributes: panel(:usability)},
      %Variation{id: :parity, attributes: panel(:parity)},
      %Variation{id: :loading, attributes: %{lanes: [], loading: true}}
    ]
  end

  defp panel(set),
    do: %{
      lanes: LaneSamples.lanes(set, &Stops.pill/1),
      top: LaneSamples.top(set),
      tray: %{LaneSamples.tray(:milestone_link) | card: LaneSamples.top(set)}
    }
end
