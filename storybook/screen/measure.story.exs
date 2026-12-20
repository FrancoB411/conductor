defmodule Storybook.Screen.Measure do
  # A Performance measure as a dashboard tile (conductor#582). Its states are: no data yet, on its goal, an hour off
  # its goal, an hour far off its goal, and not measured. Phoenix Storybook gives each state its own `id`.
  use PhoenixStorybook.Story, :component

  def function, do: &ConductorWeb.ScreenComponents.measure/1
  def container, do: ConductorWeb.Storybook.StoryBox.container("max-w-sm")

  def variations do
    [
      %Variation{
        id: :empty,
        attributes: %{
          label: "Lead time (Build to merge)",
          detail: "not counted yet",
          clock: []
        }
      },
      %Variation{
        id: :on_goal,
        attributes: %{
          label: "Owner messages per Card",
          value: "0.5",
          detail: "0.5 per Card now · goal under 1",
          values: [0, 0, 0.2, 0.6, 0.8, 0.5, 0.4, 0.5],
          clock: Enum.to_list(0..7),
          states: List.duplicate(:success, 8),
          band: {0, 1},
          state: :success
        }
      },
      %Variation{
        id: :off_goal,
        attributes: %{
          label: "Lead time (Build to merge)",
          value: "3.6",
          unit: "h",
          detail: "3.6 h median now · goal under 3.5 h",
          values: [3.1, 3.0, 2.8, 2.9, 3.0, 3.2, 3.6, 4.2, 3.6],
          clock: Enum.to_list(0..8),
          states: [
            :success,
            :success,
            :success,
            :success,
            :success,
            :success,
            :warning,
            :warning,
            :warning
          ],
          band: {1.5, 3.2},
          state: :warning
        }
      },
      %Variation{
        id: :far_off_goal,
        attributes: %{
          label: "CI wait per Card (p90)",
          value: "31",
          unit: "min",
          detail: "31 min p90 now · goal under 20 min",
          values: [6, 5, 9, 14, 18, 22, 17, 15, 19, 31],
          clock: Enum.to_list(0..9),
          states: [
            :success,
            :success,
            :success,
            :success,
            :success,
            :warning,
            :success,
            :success,
            :success,
            :error
          ],
          band: {5, 18},
          state: :error
        }
      },
      %Variation{
        id: :not_measured,
        attributes: %{
          label: "Owner messages per Card",
          measured: false,
          detail: "no value in 24 h",
          clock: []
        }
      }
    ]
  end
end
