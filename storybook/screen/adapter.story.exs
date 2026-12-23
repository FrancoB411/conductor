defmodule Storybook.Screen.Adapter do
  # An adapter of "Make it yours" on the landing page: the shortest and the longest role. Each sits in the list
  # of the page, as an item of a <dl> must.
  use PhoenixStorybook.Story, :component

  def function, do: &ConductorWeb.LandingComponents.adapter/1
  def container, do: ConductorWeb.Storybook.StoryBox.container()

  def template do
    """
    <dl class="min-w-0">
      <.psb-variation/>
    </dl>
    """
  end

  def variations do
    [
      %Variation{id: :short, attributes: %{role: "App templates", tool: "Phoenix"}},
      %Variation{id: :long, attributes: %{role: "Git host, CI and Board", tool: "Gitea"}}
    ]
  end
end
