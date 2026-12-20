defmodule Storybook.Screen.SkeletonBars do
  # The grey bars of a skeleton: the rows of a panel or a drawer before its data arrives (conductor#603).
  use PhoenixStorybook.Story, :component

  def function, do: &ConductorWeb.ScreenComponents.skeleton_bars/1
  def container, do: ConductorWeb.Storybook.StoryBox.container()

  def variations do
    [
      %Variation{id: :default, attributes: %{}}
    ]
  end
end
