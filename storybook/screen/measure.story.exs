defmodule Storybook.Screen.Measure do
  # A Performance measure: no data yet, on its goal, off its goal, and not measured.
  use PhoenixStorybook.Story, :component

  def function, do: &ConductorWeb.ScreenComponents.measure/1
  def container, do: ConductorWeb.Storybook.StoryBox.container("max-w-xs")

  def variations do
    [
      %Variation{
        id: :empty,
        attributes: %{label: "Lead time", group: "Speed", detail: "no merge yet today"}
      },
      %Variation{
        id: :on_goal,
        attributes: %{
          label: "Cards merged per hour",
          group: "Speed",
          value: "3",
          detail: "goal 2 or more · today",
          values: [0, 1, 2, 3],
          band: {2, 4},
          state: :success
        }
      },
      %Variation{
        id: :off_goal,
        attributes: %{
          label: "Lead time",
          group: "Speed",
          value: "4.2 h",
          detail: "goal under 3.5 h · today",
          values: [2.8, 3.2, 3.9, 4.2],
          band: {0, 3.5},
          state: :warning
        }
      },
      %Variation{
        id: :not_measured,
        attributes: %{
          label: "Owner messages per Card",
          group: "Reliability",
          measured: false,
          detail: "not counted yet today"
        }
      }
    ]
  end
end
