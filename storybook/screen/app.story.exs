defmodule Storybook.Screen.App do
  # The layout of the app pages (Layouts.app/1): the top bar, the side menu with the current page marked, the page in
  # the main column, and the flash group. The side menu loads as a column on a wide screen and closed on a phone, or
  # open at each width after a press on a big card of the start page. The story's box is the frame of its fixed parts.
  use PhoenixStorybook.Story, :component

  def function, do: &ConductorWeb.Layouts.app/1

  def container,
    do: ConductorWeb.Storybook.StoryBox.container("relative h-96 transform-gpu overflow-hidden")

  def imports, do: [{ConductorWeb.ScreenComponents, page_title: 1}]

  def variations do
    [
      %Variation{
        id: :progress,
        attributes: %{flash: %{}, current: :progress},
        slots: [~s(<.page_title title="Progress" />)]
      },
      %Variation{
        id: :controls,
        attributes: %{flash: %{}, current: :controls},
        slots: [~s(<.page_title title="Controls" />)]
      },
      %Variation{
        id: :menu_open,
        description: "After a press on a big card of the start page",
        attributes: %{flash: %{}, current: :progress, menu_open: true},
        slots: [~s(<.page_title title="Progress" />)]
      }
    ]
  end
end
