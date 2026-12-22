defmodule Storybook.Screen.Block do
  # A block of "It's easy to use" on the landing page: its name alone, and its name with its words, each beside its content.
  use PhoenixStorybook.Story, :component

  def function, do: &ConductorWeb.LandingComponents.block/1
  def container, do: ConductorWeb.Storybook.StoryBox.container()

  def variations do
    [
      %Variation{
        id: :name_only,
        attributes: %{title: "Start"},
        slots: ["<p>The steps</p>"]
      },
      %Variation{
        id: :with_text,
        attributes: %{title: "Fit"},
        slots: [
          """
          <:text>
            Keep the tools you already use. Don't see your stack? Ask your agent to write an adapter.
          </:text>
          <p>The adapters</p>
          """
        ]
      }
    ]
  end
end
