defmodule Storybook.Screen.HeroScene do
  # The hero scene: the still picture of the landing hero, under its shade, as the landing page shows it behind its
  # headline and the start page behind its links (conductor#363). It fills its nearest positioned parent, so the story's
  # container is that box, of the height of a hero: a template wrapper would stand in for the part on the design check. The motion runs in the browser only; a story page shows the still picture of its first frame (`still`), as a
  # browser does under reduced motion (conductor#387).
  use PhoenixStorybook.Story, :component

  def function, do: &ConductorWeb.ScreenComponents.hero_scene/1

  def container,
    do: ConductorWeb.Storybook.StoryBox.container("relative isolate h-96 overflow-hidden")

  def variations do
    [
      %Variation{
        id: :still,
        description:
          "The still picture under its shade, behind the landing page's headline and the start page's links",
        attributes: %{src: "/images/hero-first-frame.webp", still: true}
      }
    ]
  end
end
