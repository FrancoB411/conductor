defmodule Storybook.Screen.Lead do
  # A paragraph under a section heading of the landing page: short, and one that starts with what Conductor does.
  use PhoenixStorybook.Story, :component

  def function, do: &ConductorWeb.LandingComponents.lead/1
  def container, do: ConductorWeb.Storybook.StoryBox.container()

  def variations do
    [
      %Variation{id: :short, slots: ["“Sorry” doesn't cut it when an agent wipes your drive."]},
      %Variation{
        id: :long,
        slots: [
          "<strong>Your decisions outlast the agent that heard them.</strong> Conductor has each pull request reviewed against your written rules before it merges. So the next agent works by them too."
        ]
      }
    ]
  end
end
