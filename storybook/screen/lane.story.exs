defmodule Storybook.Screen.Lane do
  # A lane of the Progress page: one running Engineer in each state, and one with a long title.
  use PhoenixStorybook.Story, :component

  def function, do: &ConductorWeb.ScreenComponents.lane/1
  def container, do: ConductorWeb.Storybook.StoryBox.container()

  def variations do
    [
      %Variation{
        id: :working,
        attributes: %{
          card: 182,
          title: "The Owner sees each Card's state, its time and the Delays on the Progress page",
          state: :success,
          label: "Working",
          time: "12 min",
          until: "done about 4:40 PM"
        }
      },
      %Variation{
        id: :waiting,
        attributes: %{
          card: 203,
          title: "The Controls page",
          state: :warning,
          label: "Waiting on CI",
          time: "5 min",
          until: "done about 5:10 PM"
        }
      },
      %Variation{
        id: :owner,
        attributes: %{
          card: 117,
          title: "When an Engineer session ends, Conductor records its exit",
          state: :error,
          label: "Waits on the Owner",
          time: "2 h 10 min",
          until: "waits on you"
        }
      },
      %Variation{
        id: :long,
        attributes: %{
          card: 46,
          title:
            "The Owner opens Conductor on port 4010 and sees the Code Conductor landing page, not the Phoenix default page, with its hero motion and no flash of unstyled content",
          state: :warning,
          label: "Waiting on review",
          time: "18 min",
          until: "done about 4:55 PM"
        }
      }
    ]
  end
end
