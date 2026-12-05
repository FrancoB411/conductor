defmodule Storybook.Screen.Measure do
  # A Performance measure: no data yet, on its goal, off its goal, and not measured.
  use PhoenixStorybook.Story, :component

  def function, do: &ConductorWeb.ScreenComponents.measure/1
  def container, do: ConductorWeb.Storybook.StoryBox.container("max-w-xs")

  def variations do
    [
      %Variation{
        id: :empty,
        attributes: %{label: "Lead time", group: "Speed", detail: "no merge yet"}
      },
      %Variation{
        id: :on_goal,
        attributes: %{
          label: "Deploy frequency",
          group: "Speed",
          value: "9 / day",
          detail: "goal 5 a day · 4 weeks",
          values: [3, 5, 7, 9],
          band: {4, 6},
          state: :success
        }
      },
      %Variation{
        id: :off_goal,
        attributes: %{
          label: "Lead time",
          group: "Speed",
          value: "1.4 d",
          detail: "goal under 1 d · 4 weeks",
          values: [0.8, 1.0, 1.2, 1.4],
          band: {0.5, 1.0},
          state: :warning
        }
      },
      %Variation{
        id: :not_measured,
        attributes: %{
          label: "Tokens per card",
          group: "Speed",
          measured: false,
          detail: "until card 117 counts the tokens"
        }
      }
    ]
  end
end
