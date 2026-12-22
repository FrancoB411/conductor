defmodule Storybook.Screen.SampleGraph do
  # The small graph of sample Cards of the landing page (conductor#656).
  use PhoenixStorybook.Story, :component

  def function, do: &ConductorWeb.LandingPictures.sample_graph/1
  def container, do: ConductorWeb.Storybook.StoryBox.container("max-w-xl")

  def variations do
    [
      %Variation{id: :graph}
    ]
  end
end
