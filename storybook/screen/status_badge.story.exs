defmodule Storybook.Screen.StatusBadge do
  # A status badge in each state color: green working, amber waits, red needs the Owner, grey stopped.
  use PhoenixStorybook.Story, :component

  def function, do: &ConductorWeb.ScreenComponents.status_badge/1
  def container, do: ConductorWeb.Storybook.StoryBox.container()

  def variations do
    [
      %Variation{id: :working, attributes: %{state: :success}, slots: ["Working"]},
      %Variation{id: :waiting, attributes: %{state: :warning}, slots: ["Waiting on CI"]},
      %Variation{id: :owner, attributes: %{state: :error}, slots: ["Waits on the Owner"]},
      %Variation{id: :idle, attributes: %{state: :idle}, slots: ["Stopped"]}
    ]
  end
end
