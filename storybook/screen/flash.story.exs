defmodule Storybook.Screen.Flash do
  # A flash notice of the app pages, in each kind: info, error, and the error with a title that shows while the page
  # has lost its link to Conductor. A notice is a toast fixed to the top right of the window; the story's box holds it,
  # as its transform makes the box the frame of a fixed element.
  use PhoenixStorybook.Story, :component

  def function, do: &ConductorWeb.CoreComponents.flash/1

  def container,
    do: ConductorWeb.Storybook.StoryBox.container("relative h-40 transform-gpu overflow-hidden")

  def variations do
    [
      %Variation{
        id: :info,
        attributes: %{kind: :info, flash: %{"info" => "Saved. Each reader uses the new values."}}
      },
      %Variation{
        id: :error,
        attributes: %{
          kind: :error,
          flash: %{"error" => "Conductor cannot reach the StateKeeper."}
        }
      },
      %Variation{
        id: :with_title,
        description: "The page lost its link to Conductor",
        attributes: %{id: "client-error", kind: :error, title: "We can't find the internet"},
        slots: ["Attempting to reconnect"]
      }
    ]
  end
end
