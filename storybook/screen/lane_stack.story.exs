defmodule Storybook.Screen.LaneStack do
  # The stacked Engineer Cards of the Engineers panel (conductor#453, trimmed by conductor#485): the top card shows only
  # its title, at most 2 lines, and its PR link. The states: the four Engineers of the Usability data set, a top card of
  # a long title, and a top card of another repo, whose number shows whole.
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
    lanes = LaneSamples.lanes(:usability, &Stops.pill/1)
    top = LaneSamples.top(:usability)

    [
      %Variation{id: :trimmed, attributes: %{lanes: lanes, top: top}},
      %Variation{
        id: :long_title,
        attributes: %{
          lanes: on_top(lanes, top, &%{&1 | title: &1.title <> ", " <> &1.description}),
          top: top
        }
      },
      %Variation{
        id: :other_repo,
        attributes: %{
          lanes: on_top(lanes, top, &%{&1 | number: "Dendral-Platform#758"}),
          top: top
        }
      }
    ]
  end

  defp on_top(lanes, top, change),
    do: for(lane <- lanes, do: if(lane.id == top, do: change.(lane), else: lane))
end
