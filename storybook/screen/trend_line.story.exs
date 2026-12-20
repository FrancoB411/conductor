defmodule Storybook.Screen.TrendLine do
  # The chart of a measure over the hours of a window (conductor#582, conductor#619). Its states are: no hour, one hour
  # (nothing to draw), each hour on goal, a run off goal, and an hour far off goal. Two more states show a first
  # stretch with no value, and a chart with no band.
  use PhoenixStorybook.Story, :component

  def function, do: &ConductorWeb.ScreenComponents.trend_line/1
  def container, do: ConductorWeb.Storybook.StoryBox.container("max-w-sm")

  # The CI wait of each hour from midnight to 4 PM, in seconds, as the mockup draws it.
  @ci [6, 5, 5, 4, 5, 6, 7, 9, 14, 18, 22, 17, 15, 19, 31, 21, 16]

  def variations do
    [
      %Variation{id: :empty, attributes: %{id: "trend-empty", values: [], clock: []}},
      %Variation{
        id: :one,
        attributes: %{id: "trend-one", values: [2.5], clock: [0], states: [:success]}
      },
      %Variation{
        id: :on_goal,
        attributes: %{
          id: "trend-on-goal",
          values: [0.5, 0.4, 0.6, 0.8, 0.5, 0.4, 0.9],
          clock: Enum.to_list(0..6),
          states: List.duplicate(:success, 7),
          band: {0, 1}
        }
      },
      %Variation{
        id: :off_goal,
        attributes: %{
          id: "trend-off-goal",
          values: Enum.map(@ci, &(&1 * 60)),
          clock: Enum.to_list(0..16),
          states: Enum.map(@ci, &ci_state/1),
          band: {300, 1080}
        }
      },
      %Variation{
        id: :far_off_goal,
        attributes: %{
          id: "trend-far-off",
          values: [0, 0, 1, 0, 0, 3, 1, 0],
          clock: Enum.to_list(0..7),
          states: [:success, :success, :warning, :success, :success, :error, :warning, :success],
          band: {0, 1}
        }
      },
      %Variation{
        id: :no_value_first,
        attributes: %{
          id: "trend-no-value-first",
          values: [nil, nil, nil, 9000, 9600, 10_200, 13_000, 11_000],
          clock: Enum.to_list(0..7),
          states: [:idle, :idle, :idle, :success, :success, :success, :warning, :success],
          band: {5400, 11_520}
        }
      },
      %Variation{
        id: :no_band,
        attributes: %{
          id: "trend-no-band",
          values: [33, 33, 32, 31, 31],
          clock: Enum.to_list(0..4),
          states: List.duplicate(:success, 5)
        }
      }
    ]
  end

  defp ci_state(minutes) when minutes > 30, do: :error
  defp ci_state(minutes) when minutes >= 20, do: :warning
  defp ci_state(_minutes), do: :success
end
