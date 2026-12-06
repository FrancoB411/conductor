defmodule Storybook.Screen.WingMark do
  # The Conductor wing mark, at each size the screens show it: the top bar and the foot of every page, the landing
  # page's header, and the splash in the middle of the screen while the landing page loads.
  use PhoenixStorybook.Story, :component

  def function, do: &ConductorWeb.ScreenComponents.wing_mark/1
  def container, do: ConductorWeb.Storybook.StoryBox.container()

  def variations do
    [
      %Variation{
        id: :bar,
        description: "The top bar and the foot of every page",
        attributes: %{class: "h-8 w-9 text-accent"}
      },
      %Variation{
        id: :header,
        description: "The landing page's header",
        attributes: %{class: "h-8 w-9 mr-2 origin-bottom-left scale-125 text-accent"}
      },
      %Variation{
        id: :splash,
        description: "Alone in the middle of the screen while the landing page loads",
        attributes: %{class: "h-8 w-9 scale-150 text-accent"}
      }
    ]
  end
end
