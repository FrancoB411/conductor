defmodule Storybook.Screen.Measure do
  # A Performance measure as a dashboard tile (conductor#582). Its states are: loading before the Measures Sensor's
  # first read since the start (conductor#685), on its goal, an hour off its goal, an hour far off its goal, and not
  # measured. Phoenix Storybook gives each state its own `id`. The states
  # with a value have the info icon of conductor#645 at the right of the label; test/visual/measure_info.spec.mjs shows
  # its open pop-up on the Progress page.
  use PhoenixStorybook.Story, :component

  def function, do: &ConductorWeb.ScreenComponents.measure/1
  def container, do: ConductorWeb.Storybook.StoryBox.container("max-w-sm")

  def variations do
    [
      %Variation{
        id: :loading,
        attributes: %{
          label: "Lead time (Build to merge)",
          loading: true,
          detail: "",
          labels: []
        }
      },
      %Variation{
        id: :on_goal,
        attributes: %{
          label: "Owner messages per Card",
          value: "0.5",
          detail: "0.5 per Card now · goal under 1",
          values: [0, 0, 0.2, 0.6, 0.8, 0.5, 0.4, 0.5],
          labels: ["12 AM", nil, nil, nil, nil, nil, "6 AM", nil],
          states: List.duplicate(:success, 8),
          band: {0, 1},
          state: :success,
          info:
            info(
              "The lines you typed to the TechLead, per merged Card.",
              4,
              {1, "1"},
              {0.5, "0.5"},
              {0, 1},
              "0 to 1"
            )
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
          labels: ["12 AM", nil, nil, nil, nil, nil, "6 AM", nil, nil],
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
          state: :warning,
          info:
            info(
              "The median time from a Card’s first move into Build to its merge.",
              8,
              {3.5, "3.5 h"},
              {3.6, "3.6 h"},
              {1.5, 3.2},
              "1.5 to 3.2 h",
              far: 5
            )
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
          labels: ["12 AM", nil, nil, nil, nil, nil, "6 AM", nil, nil, nil],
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
          state: :error,
          info:
            info(
              "All the minutes one Card waited on CI, over all its rounds.",
              60,
              {20, "20 min"},
              {31, "31 min"},
              {5, 18},
              "5 to 18 min",
              far: 30
            )
        }
      },
      %Variation{
        id: :not_measured,
        attributes: %{
          label: "Owner messages per Card",
          measured: false,
          detail: "no value in 24 h",
          labels: []
        }
      }
    ]
  end

  # The words and numbers of an info pop-up, as `ConductorWeb.ProgressMeasures` gives them, in the units of the story.
  defp info(counts, scale, goal, now, band, band_label, opts \\ []),
    do: %{
      counts: counts,
      red: ["Cards wait for a free slot.", "Cards go round CI many times."],
      next: {"Needs you", "#owner-to-do"},
      caveat: nil,
      rising: false,
      scale: {scale, to_string(scale)},
      goal: goal,
      far: opts[:far],
      band: band,
      band_label: band_label,
      now: now
    }
end
