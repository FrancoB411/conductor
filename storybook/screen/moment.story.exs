defmodule Storybook.Screen.Moment do
  # The moments of the picture "While you slept" of the landing page: the agent broke, Conductor acted, the work is done,
  # and nothing to do. Each sits in the list of the picture, as an item of an <ol> must.
  use PhoenixStorybook.Story, :component

  def function, do: &ConductorWeb.LandingPictures.moment/1
  def container, do: ConductorWeb.Storybook.StoryBox.container("max-w-xl")

  def template do
    """
    <ol class="min-w-0">
      <.psb-variation/>
    </ol>
    """
  end

  def variations do
    [
      %Variation{
        id: :broke,
        attributes: %{time: "12:56 AM", kind: :broke},
        slots: ["<b>The agent stops.</b> Its login expired."]
      },
      %Variation{
        id: :conductor,
        attributes: %{time: "2:11 AM", kind: :conductor},
        slots: ["<b>Conductor sends the failure</b> to the agent. It fixes the test."]
      },
      %Variation{
        id: :done,
        attributes: %{time: "2:47 AM", kind: :done},
        slots: ["<b>Merged.</b>"]
      },
      %Variation{
        id: :idle,
        attributes: %{time: "7:30 AM", kind: :idle},
        slots: ["You wake up."]
      }
    ]
  end
end
