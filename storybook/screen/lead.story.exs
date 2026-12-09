defmodule Storybook.Screen.Lead do
  # A paragraph under a section heading of the landing page: short, and as long as the longest on the page.
  use PhoenixStorybook.Story, :component

  def function, do: &ConductorWeb.LandingComponents.lead/1
  def container, do: ConductorWeb.Storybook.StoryBox.container()

  def variations do
    [
      %Variation{
        id: :short,
        slots: ["Using Conductor is easier than making an off-by-one error:"]
      },
      %Variation{
        id: :long,
        slots: [
          "Conductor keeps the music playing while you're away. When an agent stalls, Conductor wakes it up, gives it context, and puts it back to work on its next step. It even survives restarts and login expirations. So your work gets done fast, and the agents only stop for the questions only you can answer."
        ]
      }
    ]
  end
end
