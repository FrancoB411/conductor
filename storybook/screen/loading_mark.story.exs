defmodule Storybook.Screen.LoadingMark do
  # The word "Loading" of a skeleton, with its dot that pulses (conductor#603).
  use PhoenixStorybook.Story, :component

  def function, do: &ConductorWeb.ScreenComponents.loading_mark/1
  def container, do: ConductorWeb.Storybook.StoryBox.container()

  def variations do
    [
      %Variation{id: :default, attributes: %{}}
    ]
  end
end
