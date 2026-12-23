defmodule Storybook.Screen.Step do
  # The steps of "It's easy to use" on the landing page: an old step with its line and the new one, the same
  # with who does it, and the last step in the accent. Each sits in the list of the page, as an item of an <ol> must.
  use PhoenixStorybook.Story, :component

  def function, do: &ConductorWeb.LandingComponents.step/1
  def container, do: ConductorWeb.Storybook.StoryBox.container()

  def template do
    """
    <ol class="old-new-steps grid gap-6.5">
      <.psb-variation/>
    </ol>
    """
  end

  def variations do
    [
      %Variation{id: :step, attributes: %{old: "Drag them to Build.", new: "Say “go.”"}},
      %Variation{
        id: :with_text,
        attributes: %{old: "Review the pull request.", new: "Do nothing."},
        slots: [
          "Conductor's agent reviewer checks the pull request against the Card and your rules and merges it."
        ]
      },
      %Variation{id: :last, attributes: %{new: "Profit."}}
    ]
  end
end
