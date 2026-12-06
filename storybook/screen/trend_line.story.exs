defmodule Storybook.Screen.TrendLine do
  # A line on its grey normal band: no value, one value (nothing to draw), a few values, 30 days of count, a line with
  # no band (grey), and a line that leaves its band (red).
  use PhoenixStorybook.Story, :component

  def function, do: &ConductorWeb.ScreenComponents.trend_line/1
  def container, do: ConductorWeb.Storybook.StoryBox.container("max-w-xl")

  def variations do
    [
      %Variation{id: :empty, attributes: %{values: []}},
      %Variation{id: :one, attributes: %{values: [81]}},
      %Variation{
        id: :short,
        attributes: %{values: [95, 95, 91, 91, 87, 81], band: {85, 92}, state: :success}
      },
      %Variation{
        id: :long,
        attributes: %{
          values: Enum.map(0..29, &(140 - &1 * 2 + rem(&1 * 7, 5))),
          band: {90, 110},
          state: :warning
        }
      },
      %Variation{id: :no_band, attributes: %{values: [33, 33, 32, 31, 31], state: :idle}},
      %Variation{
        id: :off_band,
        attributes: %{values: [12, 14, 19, 26, 41], band: {10, 20}, state: :error}
      }
    ]
  end
end
