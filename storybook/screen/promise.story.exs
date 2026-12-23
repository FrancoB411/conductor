defmodule Storybook.Screen.Promise do
  # A part of the promise of the landing page: a link to the section of the same name. It sits in the list of the page,
  # as an item of a <ul> must.
  use PhoenixStorybook.Story, :component

  def function, do: &ConductorWeb.LandingComponents.promise/1
  def container, do: ConductorWeb.Storybook.StoryBox.container()

  def template do
    """
    <ul class="mb-5 text-xl font-semibold leading-tight tracking-tight sm:text-2xl lg:mb-0 lg:grid lg:auto-rows-fr lg:text-3xl">
      <.psb-variation/>
    </ul>
    """
  end

  def variations do
    [
      %Variation{id: :short, attributes: %{href: "#way"}, slots: ["Your way"]},
      %Variation{id: :long, attributes: %{href: "#safe"}, slots: ["Without breaking everything"]}
    ]
  end
end
