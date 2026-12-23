defmodule Storybook.Screen.UserHome do
  # The homes of the picture "One machine, separate users" of the landing page: that of the user, and that of an agent.
  use PhoenixStorybook.Story, :component

  def function, do: &ConductorWeb.LandingPictures.user_home/1
  def container, do: ConductorWeb.Storybook.StoryBox.container("max-w-xl")

  def variations do
    [
      %Variation{
        id: :you,
        attributes: %{name: "You", you: true},
        slots: ["Your files, your keys, your photos"]
      },
      %Variation{
        id: :agent,
        attributes: %{name: "Agent 1"},
        slots: [
          ~s($ rm -rf /home/you<br /><span class="text-error">Permission denied</span>)
        ]
      }
    ]
  end
end
