defmodule Storybook.Screen.GraphCard do
  # A Graph card of a milestone graph (conductor#485), in each state: a Card an Engineer works on (Live), one waiting
  # on CI, a Draft, a Pending Card in Build that no Engineer works on (conductor#569), a done Card, the picked Card, a
  # Card that five Cards wait on, a Card of another milestone, and a Card of no milestone. Each at the width of a Card
  # of the graph.
  use PhoenixStorybook.Story, :component

  alias Conductor.Core.Stops
  alias ConductorWeb.Storybook.LaneSamples

  def function, do: &ConductorWeb.LaneComponents.graph_card/1
  def layout, do: :one_column
  def container, do: ConductorWeb.Storybook.StoryBox.container("max-w-46")

  def variations do
    [
      %Variation{id: :working, attributes: card("Franco runs", "Dendral-Platform#814")},
      %Variation{id: :ci, attributes: card("Franco sees", "dendral-dashboard#239")},
      %Variation{id: :draft, attributes: card("Franco runs", "Dendral-Platform#815")},
      %Variation{id: :pending, attributes: pending("Franco runs", "Dendral-Platform#815")},
      %Variation{id: :done, attributes: card("Franco runs", "Dendral-Platform#812")},
      %Variation{
        id: :picked,
        attributes: %{card("Franco runs", "Dendral-Platform#814") | picked: true}
      },
      %Variation{id: :hotspot, attributes: card("Franco runs", "Dendral-Platform#813")},
      %Variation{
        id: :other_milestone,
        attributes: card("Franco rebuilds", "Dendral-Platform#821")
      },
      %Variation{
        id: :no_milestone,
        attributes: card("Franco has every key", "Dendral-Platform#900")
      }
    ]
  end

  # The node of the Draft `card`, as the graph draws it once the Card is in Build and waits for an Engineer.
  defp pending(start, card) do
    attributes = card(start, card)
    %{attributes | card: %{attributes.card | state: :pending, pill: {"Pending", :open}}}
  end

  # The node of `card` in the graph of the milestone whose title starts with `start`.
  defp card(start, card),
    do: %{card: LaneSamples.graph_node(&Stops.pill/1, start, card), picked: false}
end
