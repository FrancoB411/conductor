defmodule Storybook.Screen.Notice do
  # An alert: a source that does not answer, a saved change, and a long message.
  use PhoenixStorybook.Story, :component

  def function, do: &ConductorWeb.ScreenComponents.notice/1
  def container, do: ConductorWeb.Storybook.StoryBox.container()

  def variations do
    [
      %Variation{
        id: :error,
        attributes: %{kind: :error},
        slots: [
          "Conductor cannot reach the StateKeeper. The page shows the state of 4:12 PM and updates when it answers."
        ]
      },
      %Variation{
        id: :saved,
        attributes: %{kind: :success},
        slots: ["Saved. Each reader uses the new values at its next pass."]
      },
      %Variation{
        id: :long,
        attributes: %{kind: :error},
        slots: [
          "The live view lost its link to Conductor. It shows the board of 4:12 PM and comes back by itself, as soon as the server answers again; nothing you see here is lost, and nothing here changes a Card."
        ]
      }
    ]
  end
end
