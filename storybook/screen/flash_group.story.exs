defmodule Storybook.Screen.FlashGroup do
  # The flash group of the app pages (Layouts.app/1): no notice, and an info and an error notice at once. Its notices
  # of a lost link stay hidden while the page is linked. The story's box holds the toasts, as in the flash story.
  use PhoenixStorybook.Story, :component

  def function, do: &ConductorWeb.Layouts.flash_group/1

  def container,
    do: ConductorWeb.Storybook.StoryBox.container("relative h-60 transform-gpu overflow-hidden")

  def variations do
    [
      %Variation{id: :empty, attributes: %{id: "flash-group-empty", flash: %{}}},
      %Variation{
        id: :both,
        attributes: %{
          flash: %{
            "info" => "Saved. Each reader uses the new values.",
            "error" => "Conductor cannot reach the StateKeeper."
          }
        }
      }
    ]
  end
end
