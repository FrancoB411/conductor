defmodule Storybook.Screen.LaneStack do
  # The stacked Lane cards of the Engineers panel (conductor#453), with the two data sets of the approved mockup:
  # four Engineers, one of them Delayed and one past its ETA, and the six Engineers of the Feature parity replay. A
  # press on a strip brings its card to the top, with its title, its now line, its description and its PR link.
  use PhoenixStorybook.Story, :component

  alias Conductor.Core.Stops
  alias ConductorWeb.Storybook.LaneSamples

  def function, do: &ConductorWeb.LaneComponents.lane_stack/1
  # One column: each state takes the full width of the page, as on the Progress page.
  def layout, do: :one_column

  # No side padding: the Storybook's own frame stands in for the page's gutter, so at 390 px the part gets about the
  # width that it gets on a phone.
  def container, do: ConductorWeb.Storybook.StoryBox.container("px-0!")

  def variations do
    [
      %Variation{
        id: :usability,
        attributes: %{
          lanes: LaneSamples.lanes(:usability, &Stops.pill/1),
          top: LaneSamples.top(:usability)
        }
      },
      %Variation{
        id: :parity,
        attributes: %{
          lanes: LaneSamples.lanes(:parity, &Stops.pill/1),
          top: LaneSamples.top(:parity)
        }
      }
    ]
  end
end
