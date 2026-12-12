defmodule Storybook.Screen.DependencyTray do
  # The dependency tray of the Engineers panel (conductor#453). In the state many, the top card (#219) waits on 4
  # Cards and 16 Cards wait on it: the milestone bar runs along the top edge, "14 of 93 closed · 6 running", and the
  # side with more than 5 Cards shows them compact, with squared arrows. The state few is the Usability data set, and
  # none a Draft Card with no dependencies, picked from its chip, so no Lane card stands on the tray.
  use PhoenixStorybook.Story, :component

  alias Conductor.Core.Stops
  alias ConductorWeb.Storybook.LaneSamples

  def function, do: &ConductorWeb.LaneComponents.dependency_tray/1
  # One column: each state takes the full width of the page, as on the Progress page.
  def layout, do: :one_column

  # No side padding: the Storybook's own frame stands in for the page's gutter, so at 390 px the part gets about the
  # width that it gets on a phone.
  def container, do: ConductorWeb.Storybook.StoryBox.container("px-0!")

  def variations do
    [
      %Variation{id: :many, attributes: LaneSamples.tray(:parity, &Stops.pill/1)},
      %Variation{id: :few, attributes: LaneSamples.tray(:usability, &Stops.pill/1)},
      %Variation{
        id: :none,
        attributes:
          Map.put(
            LaneSamples.tray(:usability, &Stops.pill/1, "Dendral-Platform#761"),
            :alone,
            true
          )
      }
    ]
  end
end
