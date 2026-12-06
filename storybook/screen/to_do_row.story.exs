defmodule Storybook.Screen.ToDoRow do
  # A to-do row: a Delay for the Owner, a Wait on the TechLead's list, and a long title that the row cuts.
  use PhoenixStorybook.Story, :component

  def function, do: &ConductorWeb.ScreenComponents.to_do_row/1
  def container, do: ConductorWeb.Storybook.StoryBox.container("max-w-xl")

  def variations do
    [
      %Variation{
        id: :delay,
        attributes: %{
          card: 46,
          title: "The landing page at /",
          reason: "Review asks a question only you can answer",
          time: "48 min",
          state: :error
        }
      },
      %Variation{
        id: :wait,
        attributes: %{
          card: 203,
          title: "The Controls page",
          reason: "Waits on CI, under its 20 min budget",
          time: "5 min",
          state: :warning
        }
      },
      %Variation{
        id: :long,
        attributes: %{
          card: 117,
          title:
            "When an Engineer session ends, Conductor records its exit and its token counts, even after a crash",
          reason: "The merge waits on your approval",
          time: "2 h 10 min",
          state: :error
        }
      }
    ]
  end
end
