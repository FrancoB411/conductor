defmodule Storybook.Screen.ThemeSwitch do
  # The theme switch of the top bar and the landing page's header (conductor#364): the page shows the button of the
  # other theme, the moon in the light theme and the sun in the dark one.
  use PhoenixStorybook.Story, :component

  def function, do: &ConductorWeb.ScreenComponents.theme_switch/1
  def container, do: ConductorWeb.Storybook.StoryBox.container()

  def variations do
    [
      %Variation{
        id: :switch,
        description: "The moon in the light theme, the sun in the dark theme"
      }
    ]
  end
end
