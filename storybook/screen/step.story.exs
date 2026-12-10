defmodule Storybook.Screen.Step do
  # The steps of "As Easy as 1, 2, 3" on the landing page: a step on its line, and the last step with its filled dot.
  # Each sits in the list of the page, as an item of an <ol> must.
  use PhoenixStorybook.Story, :component

  def function, do: &ConductorWeb.LandingComponents.step/1
  def container, do: ConductorWeb.Storybook.StoryBox.container()

  def template do
    """
    <ol class="ml-1.5 mt-8 grid border-l border-line sm:ml-0 sm:mt-12 sm:grid-cols-4 sm:border-l-0">
      <.psb-variation/>
    </ol>
    """
  end

  def variations do
    [
      %Variation{id: :step, attributes: %{title: "Write"}, slots: ["your cards."]},
      %Variation{id: :last, attributes: %{title: "Profit.", last: true}}
    ]
  end
end
