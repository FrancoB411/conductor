defmodule Storybook.Screen.Adapter do
  # An adapter tile of the landing page's tools section: a short role and tool, and the longest of the page. Each sits
  # in the list of the page, as an item of a <dl> must.
  use PhoenixStorybook.Story, :component

  def function, do: &ConductorWeb.LandingComponents.adapter/1
  def container, do: ConductorWeb.Storybook.StoryBox.container()

  def template do
    """
    <dl class="mt-10 grid gap-3 md:grid-cols-2">
      <.psb-variation/>
    </dl>
    """
  end

  def variations do
    [
      %Variation{id: :short, attributes: %{role: "Git host", tool: "Gitea"}},
      %Variation{id: :long, attributes: %{role: "AI coding tool", tool: "Claude Code"}}
    ]
  end
end
