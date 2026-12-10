defmodule Storybook.Screen.Icon do
  # A hero icon, as the pages draw it: the icons of the start page's big cards, the arrow, and the spinning arrows of a
  # lost link.
  use PhoenixStorybook.Story, :component

  def function, do: &ConductorWeb.CoreComponents.icon/1
  def container, do: ConductorWeb.Storybook.StoryBox.container()

  def variations do
    [
      %Variation{id: :default, attributes: %{name: "hero-arrow-right"}},
      %Variation{id: :accent, attributes: %{name: "hero-chart-bar", class: "size-5 text-accent"}},
      %Variation{id: :muted, attributes: %{name: "hero-book-open", class: "size-5 text-muted"}},
      %Variation{
        id: :spinning,
        attributes: %{name: "hero-arrow-path", class: "size-3 motion-safe:animate-spin"}
      }
    ]
  end
end
