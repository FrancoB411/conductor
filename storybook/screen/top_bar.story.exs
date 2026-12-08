defmodule Storybook.Screen.TopBar do
  # The top bar of every page: the app pages (Progress, Controls) and the public board (no side menu).
  use PhoenixStorybook.Story, :component

  def function, do: &ConductorWeb.ScreenComponents.top_bar/1
  def container, do: ConductorWeb.Storybook.StoryBox.container()

  def variations do
    [
      %Variation{id: :app, description: "An app page: the side-panel icon opens the side menu"},
      %Variation{
        id: :menu_open,
        description: "The side menu is open: the right strip of the side-panel icon is filled",
        attributes: %{menu_open: true}
      },
      %Variation{
        id: :public,
        description: "The public board: a read-only badge, and no side menu",
        attributes: %{badge: "Live demo · read only", menu: :none}
      }
    ]
  end
end
