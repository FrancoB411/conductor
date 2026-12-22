defmodule Storybook.Screen.Attempt do
  # The rows of the picture "What the agent tried" of the landing page: an act that passed, and one that broke a rule.
  # Each sits in the list of the picture, as an item of a <ul> must.
  use PhoenixStorybook.Story, :component

  def function, do: &ConductorWeb.LandingPictures.attempt/1
  def container, do: ConductorWeb.Storybook.StoryBox.container("max-w-xl")

  def template do
    """
    <ul class="min-w-0">
      <.psb-variation/>
    </ul>
    """
  end

  def variations do
    [
      %Variation{id: :passed, attributes: %{act: "mix test", verdict: "Allowed", passed: true}},
      %Variation{
        id: :broke_a_rule,
        attributes: %{act: "Pull request: add a second database", verdict: "Sent back"},
        slots: ["Your rule: one database, Postgres."]
      }
    ]
  end
end
