defmodule Storybook.Screen.GraphCard do
  # A Graph card of the dependency tray (conductor#453): a Card that waits with its reason, the picked Card in the
  # middle, a compact Card of a side with many Cards, and a Card of another milestone.
  use PhoenixStorybook.Story, :component

  alias Conductor.Core.Stops
  alias ConductorWeb.Storybook.LaneSamples

  def function, do: &ConductorWeb.LaneComponents.graph_card/1
  # One column: each state takes the full width of the page, as on the Progress page.
  def layout, do: :one_column
  def container, do: ConductorWeb.Storybook.StoryBox.container("@container max-w-80")

  def variations do
    usability = LaneSamples.tray(:usability, &Stops.pill/1)
    parity = LaneSamples.tray(:parity, &Stops.pill/1)

    [
      %Variation{id: :waits, attributes: %{card: usability.cards["Dendral-Platform#760"]}},
      %Variation{id: :center, attributes: %{card: parity.picked, center: true}},
      %Variation{id: :compact, attributes: %{card: parity.cards["conductor#203"], compact: true}},
      %Variation{id: :other, attributes: %{card: usability.cards["conductor#449"]}}
    ]
  end
end
