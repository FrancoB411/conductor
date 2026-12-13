defmodule Storybook.Screen.LaneStrip do
  # A Lane strip of the Engineers panel (conductor#453): the number, the title preview, the total time right-aligned
  # with the ETA, and the pill. Its ETA is amber past its time, and red once Conductor marks the Card Delayed.
  use PhoenixStorybook.Story, :component

  alias Conductor.Core.Stops
  alias ConductorWeb.Storybook.LaneSamples

  def function, do: &ConductorWeb.LaneComponents.lane_strip/1
  # One column: each state takes the full width of the page, as on the Progress page.
  def layout, do: :one_column
  def container, do: ConductorWeb.Storybook.StoryBox.container("@container")

  def variations do
    [lane, late, _waits, delayed] = LaneSamples.lanes(:usability, &Stops.pill/1)

    [
      %Variation{id: :on_time, attributes: %{lane: lane, stack: "strip-stack"}},
      %Variation{id: :late, attributes: %{lane: late, stack: "strip-stack"}},
      %Variation{id: :delayed, attributes: %{lane: delayed, stack: "strip-stack"}}
    ]
  end
end
