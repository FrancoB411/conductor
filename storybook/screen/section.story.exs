defmodule Storybook.Screen.Section do
  # A section of the landing page: its quote heading with the paragraphs under it, alone and with the Contain and
  # Control boxes after them.
  use PhoenixStorybook.Story, :component

  def function, do: &ConductorWeb.LandingComponents.section/1
  def container, do: ConductorWeb.Storybook.StoryBox.container()
  def imports, do: [{ConductorWeb.LandingComponents, lead: 1, feature: 1}]

  def variations do
    [
      %Variation{
        id: :heading,
        attributes: %{id: "stopped", title: "“The Agent Stopped at 12:56 AM...”"},
        slots: [
          """
          <:lead>
            <.lead>
              You know the problem. Agents are lazy. You leave'em working and come back later to find they stopped five minutes after you left.
            </.lead>
            <.lead>
              Conductor keeps the music playing while you're away. When an agent stalls, Conductor wakes it up, gives it context, and puts it back to work on its next step.
            </.lead>
          </:lead>
          """
        ]
      },
      %Variation{
        id: :with_features,
        attributes: %{title: "“You're right. I made a mistake...”"},
        slots: [
          """
          <:lead>
            <.lead>
              “Sorry” doesn't cut it when an agent wipes your drive. Conductor contains and controls every run.
            </.lead>
          </:lead>
          <div class="mt-10 grid gap-4 md:grid-cols-2">
            <.feature title="Contain">
              Each agent runs as its own Linux user with an isolated copy of your repo.
            </.feature>
            <.feature title="Control">
              Conductor wraps every command an agent runs.
            </.feature>
          </div>
          """
        ]
      }
    ]
  end
end
