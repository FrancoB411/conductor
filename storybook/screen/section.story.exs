defmodule Storybook.Screen.Section do
  # A section of the landing page: with what the agent says, a paragraph and the picture beside them, and with one
  # column, as "It's easy to use" with its blocks.
  use PhoenixStorybook.Story, :component

  def function, do: &ConductorWeb.LandingComponents.section/1
  def container, do: ConductorWeb.Storybook.StoryBox.container()
  def imports, do: [{ConductorWeb.LandingPictures, picture: 1, moment: 1}]

  def variations do
    [
      %Variation{
        id: :with_picture,
        attributes: %{
          id: "finish",
          title: "Finish the job",
          quote: "“The Agent Stopped at 12:56 AM...”"
        },
        slots: [
          """
          <:lead>
            <p class="mt-5 max-w-prose leading-relaxed text-muted">
              Through CI, through review, through the merge.
            </p>
          </:lead>
          <.picture title="While you slept">
            <ol>
              <.moment time="2:47 AM" kind={:done}><b>Merged.</b></.moment>
              <.moment time="7:30 AM" kind={:idle}>You wake up.</.moment>
            </ol>
          </.picture>
          """
        ]
      },
      %Variation{
        id: :one_column,
        attributes: %{id: "easy", title: "It's easy to use"},
        slots: [
          """
          <p class="max-w-prose leading-relaxed text-muted">Keep the tools you already use.</p>
          """
        ]
      }
    ]
  end
end
