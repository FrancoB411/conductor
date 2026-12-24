defmodule Storybook.Screen.TrendLine do
  # The chart of a measure over the hours of a window (conductor#582, conductor#619), or over days (conductor#733). Its
  # states are: no hour, one hour
  # (nothing to draw), each hour on goal, a run off goal, and an hour far off goal. Two more states show a first
  # stretch with no value, and a chart with no band. The last state shows days: two gaps with one day between them, and
  # the dashed line to today.
  use PhoenixStorybook.Story, :component

  def function, do: &ConductorWeb.ScreenComponents.trend_line/1
  def container, do: ConductorWeb.Storybook.StoryBox.container("max-w-sm")

  # The CI wait of each hour from midnight to 4 PM, in seconds, as the mockup draws it.
  @ci [6, 5, 5, 4, 5, 6, 7, 9, 14, 18, 22, 17, 15, 19, 31, 21, 16]

  def variations do
    [
      %Variation{id: :empty, attributes: %{id: "trend-empty", values: [], labels: []}},
      %Variation{
        id: :one,
        attributes: %{id: "trend-one", values: [2.5], labels: hours(0), states: [:success]}
      },
      %Variation{
        id: :on_goal,
        attributes: %{
          id: "trend-on-goal",
          values: [0.5, 0.4, 0.6, 0.8, 0.5, 0.4, 0.9],
          labels: hours(6),
          states: List.duplicate(:success, 7),
          band: {0, 1}
        }
      },
      %Variation{
        id: :off_goal,
        attributes: %{
          id: "trend-off-goal",
          values: Enum.map(@ci, &(&1 * 60)),
          labels: hours(16),
          states: Enum.map(@ci, &ci_state/1),
          band: {300, 1080}
        }
      },
      %Variation{
        id: :far_off_goal,
        attributes: %{
          id: "trend-far-off",
          values: [0, 0, 1, 0, 0, 3, 1, 0],
          labels: hours(7),
          states: [:success, :success, :warning, :success, :success, :error, :warning, :success],
          band: {0, 1}
        }
      },
      %Variation{
        id: :no_value_first,
        attributes: %{
          id: "trend-no-value-first",
          values: [nil, nil, nil, 9000, 9600, 10_200, 13_000, 11_000],
          labels: hours(7),
          states: [:idle, :idle, :idle, :success, :success, :success, :warning, :success],
          band: {5400, 11_520}
        }
      },
      %Variation{
        id: :no_band,
        attributes: %{
          id: "trend-no-band",
          values: [33, 33, 32, 31, 31],
          labels: hours(4),
          states: List.duplicate(:success, 5)
        }
      },
      %Variation{
        id: :days,
        attributes: %{
          id: "trend-days",
          values: [12, 15, 9, 14, nil, 18, nil, 0, 11, 16, 24, 19, 22, 27, 6],
          labels: ["Nov 23", nil, nil, nil, nil, nil, nil, "Nov 30"] ++ List.duplicate(nil, 7),
          states: for(i <- 0..14, do: if(i in [4, 6], do: :idle, else: :success)),
          band: {9, 24},
          end_label: "today",
          span: "each of the last 15 days",
          open_end: true
        }
      }
    ]
  end

  # The labels of the hours from midnight to `last`.
  defp hours(last), do: for(h <- 0..last, do: %{0 => "12 AM", 6 => "6 AM", 12 => "12 PM"}[h])

  defp ci_state(minutes) when minutes > 30, do: :error
  defp ci_state(minutes) when minutes >= 20, do: :warning
  defp ci_state(_minutes), do: :success
end
