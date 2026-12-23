defmodule Storybook.Screen.Picture do
  # The panel of a picture of the landing page: its title and the picture.
  use PhoenixStorybook.Story, :component

  def function, do: &ConductorWeb.LandingPictures.picture/1
  def container, do: ConductorWeb.Storybook.StoryBox.container("max-w-xl")

  def variations do
    [
      %Variation{
        id: :panel,
        attributes: %{title: "While you slept"},
        slots: ["<p>The moments of the night</p>"]
      }
    ]
  end
end
