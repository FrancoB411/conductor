defmodule Storybook.Screen.LaneDeck do
  # The deck of sample Lane cards of the landing page, as it stands before its motion starts (conductor#656).
  use PhoenixStorybook.Story, :component

  def function, do: &ConductorWeb.LandingPictures.lane_deck/1
  def container, do: ConductorWeb.Storybook.StoryBox.container("max-w-xl")

  def variations do
    [
      %Variation{id: :still}
    ]
  end
end
