defmodule Storybook.Screen.SideMenu do
  # The side menu of the app pages, open, with each page as the current one.
  use PhoenixStorybook.Story, :component

  def function, do: &ConductorWeb.ScreenComponents.side_menu/1
  def container, do: ConductorWeb.Storybook.StoryBox.container()

  def variations do
    [
      %Variation{id: :progress, attributes: %{current: :progress, open: true}},
      %Variation{id: :board, attributes: %{current: :board, open: true}},
      %Variation{id: :controls, attributes: %{current: :controls, open: true}}
    ]
  end
end
