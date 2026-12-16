defmodule Storybook.Screen.BigCard do
  # A big card of the start page (conductor#363): Progress and Controls open the page with its side menu open, and the
  # Docs card opens the Docs in a new tab.
  use PhoenixStorybook.Story, :component

  def function, do: &ConductorWeb.ScreenComponents.big_card/1
  def container, do: ConductorWeb.Storybook.StoryBox.container("max-w-sm")

  def variations do
    [
      %Variation{
        id: :progress,
        attributes: %{
          id: "start-progress",
          href: "/progress?menu=open",
          icon: "hero-chart-bar",
          title: "Progress",
          line: "What each Engineer does now, the to-do lists, the milestones and the measures."
        }
      },
      %Variation{
        id: :controls,
        attributes: %{
          id: "start-controls",
          href: "/controls?menu=open",
          icon: "hero-adjustments-horizontal",
          title: "Controls",
          line: "The Settings that Conductor works by, such as the number of Engineers."
        }
      },
      %Variation{
        id: :docs,
        description: "Opens the Docs in a new tab",
        attributes: %{
          id: "start-docs",
          href: "/docs/index.html",
          new_tab: true,
          icon: "hero-book-open",
          title: "Docs",
          line: "How Conductor works: the README, the guides and each module."
        }
      }
    ]
  end
end
