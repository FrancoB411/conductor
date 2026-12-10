defmodule Storybook.Screen.NewTab do
  # A button of the landing page that opens another site or the Docs in a new tab: the filled one and the outlined
  # one, at the sizes the page uses.
  use PhoenixStorybook.Story, :component

  def function, do: &ConductorWeb.LandingComponents.new_tab/1
  def container, do: ConductorWeb.Storybook.StoryBox.container()

  def variations do
    [
      %Variation{
        id: :accent,
        attributes: %{id: "end-github", href: "https://github.com/", class: "btn-accent px-5"},
        slots: ["View source"]
      },
      %Variation{
        id: :outline,
        attributes: %{
          id: "hero-docs",
          href: "/docs/index.html",
          class: "btn-outline border-line px-5"
        },
        slots: ["Read the docs"]
      },
      %Variation{
        id: :small,
        attributes: %{
          id: "top-github",
          href: "https://github.com/",
          class: "btn-outline border-line btn-sm px-5"
        },
        slots: ["View source"]
      }
    ]
  end
end
