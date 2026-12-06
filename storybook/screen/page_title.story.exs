defmodule Storybook.Screen.PageTitle do
  # The title of a page, with and without the line under it.
  use PhoenixStorybook.Story, :component

  def function, do: &ConductorWeb.ScreenComponents.page_title/1
  def container, do: ConductorWeb.Storybook.StoryBox.container()

  def variations do
    [
      %Variation{id: :title, attributes: %{title: "Progress"}},
      %Variation{
        id: :with_line,
        attributes: %{title: "Conductor builds itself"},
        slots: ["A live, read-only view of the Board. You can look; nothing here changes a Card."]
      },
      %Variation{
        id: :long,
        attributes: %{
          title:
            "The limit of Engineers that run at one time follows the change failure rate of the last 7 days"
        }
      }
    ]
  end
end
