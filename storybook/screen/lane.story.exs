defmodule Storybook.Screen.Lane do
  # A lane of the Progress page: one running Engineer in each state, and one with a long title and a long line of its
  # Action log (conductor#182: the lane shows the newest line of the Action log, and no "done about").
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
          line: "Started the Engineer: the Owner moved the Card into Build."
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
          line: "Pushed commit 3f2a1c0: CI runs."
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
          line: "Saved a Delay: the merge waits on the Owner."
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
          line:
            "Ran the code review of commit 9b0e7d4 again: the TechLead asked to run the check again after a long round of fixes on the landing page"
        }
      }
    ]
  end
end
