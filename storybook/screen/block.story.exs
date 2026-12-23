defmodule Storybook.Screen.Block do
  # A block of "It's easy to use" on the landing page: its name and its words, beside its content.
  use PhoenixStorybook.Story, :component

  def function, do: &ConductorWeb.LandingComponents.block/1
  def container, do: ConductorWeb.Storybook.StoryBox.container()

  def variations do
    [
      %Variation{
        id: :with_text,
        attributes: %{title: "Make it yours"},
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
