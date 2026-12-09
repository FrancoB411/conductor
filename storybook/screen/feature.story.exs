defmodule Storybook.Screen.Feature do
  # A box of two side by side on the landing page: the Contain and Control pair.
  use PhoenixStorybook.Story, :component

  def function, do: &ConductorWeb.LandingComponents.feature/1
  def container, do: ConductorWeb.Storybook.StoryBox.container("max-w-xl")

  def variations do
    [
      %Variation{
        id: :contain,
        attributes: %{title: "Contain"},
        slots: [
          "Each agent runs as its own Linux user with an isolated copy of your repo. It cannot touch your personal files or another agent's work. When the card is done, the environment gets wiped clean."
        ]
      },
      %Variation{
        id: :control,
        attributes: %{title: "Control"},
        slots: [
          "Conductor wraps every command an agent runs. You see everything it executes and decide which commands to allow using a custom allow list."
        ]
      }
    ]
  end
end
