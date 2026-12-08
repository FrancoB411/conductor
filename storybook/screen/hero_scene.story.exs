defmodule Storybook.Screen.HeroScene do
  # The hero scene: the still picture of the landing hero, under its shade, as the landing page shows it behind its
  # headline and the start page behind its links (conductor#363). It fills its nearest positioned parent, so the story
  # gives it a box of the height of a hero. The motion runs in the browser only; a story page shows the still picture.
  use PhoenixStorybook.Story, :component

  def function, do: &ConductorWeb.ScreenComponents.hero_scene/1
  def container, do: ConductorWeb.Storybook.StoryBox.container()

  def template do
    """
    <div class="relative isolate h-96 overflow-hidden">
      <.psb-variation/>
    </div>
    """
  end

  def variations do
    [
      %Variation{
        id: :still,
        description:
          "The still picture under its shade, behind the landing page's headline and the start page's links",
        attributes: %{src: "/images/hero-threshold.webp"}
      }
    ]
  end
end
