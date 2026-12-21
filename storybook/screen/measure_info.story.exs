defmodule Storybook.Screen.MeasureInfo do
  # The info icon of a Performance measure and its pop-up (conductor#645). Its states are: a value off the end of its
  # scale, a measure with a caveat of weak data, and a measure that rises to its goal. A story page has no script, so
  # it shows the icon; a click opens the pop-up in the center of the window. test/visual/measure_info.spec.mjs shows
  # each open pop-up on the Progress page, placed by assets/js/measure_info.js.
  use PhoenixStorybook.Story, :component

  def function, do: &ConductorWeb.ScreenComponents.measure_info/1
  def container, do: ConductorWeb.Storybook.StoryBox.container("max-w-sm")

  def variations do
    [
      %Variation{
        id: :off_scale,
        attributes: %{
          id: "info-off-scale",
          label: "CI wait per Card (p90)",
          state: :error,
          info:
            info(
              "All the minutes one Card waited on CI, over all its rounds. 9 of 10 merged Cards waited less.",
              {3600, "1 h"},
              {1200, "20 min"},
              {9000, "2.5 h"},
              far: 1800,
              band: {300, 1080},
              band_label: "5 to 18 min"
            )
        }
      },
      %Variation{
        id: :caveat,
        attributes: %{
          id: "info-caveat",
          label: "Change failure rate",
          state: :success,
          info:
            info(
              "The share of merges whose commit on master shows red CI.",
              {0.4, "40%"},
              {0.15, "15%"},
              {0, "0%"},
              far: 0.25,
              band: {0, 0.15},
              band_label: "0 to 15%",
              caveat:
                "Only the nightly run tests master, so about 1 merge in 24 gets a result. 0% here means “not measured”."
            )
        }
      },
      %Variation{
        id: :rising,
        attributes: %{
          id: "info-rising",
          label: "Cards merged per hour",
          state: :warning,
          info:
            info("How many Cards Gitea merged in each hour.", {4, "4/h"}, {2, "2/h"}, {1, "1/h"},
              rising: true,
              band: {1, 3.5},
              band_label: "1 to 3.5/h"
            )
        }
      }
    ]
  end

  # The words and numbers of an info pop-up, as `ConductorWeb.ProgressMeasures` gives them.
  defp info(counts, scale, goal, now, opts),
    do: %{
      counts: counts,
      red: [
        "Cards wait for a free slot.",
        "Cards go round CI many times.",
        "Cards wait for your answer."
      ],
      next: {"Needs you", "#owner-to-do"},
      caveat: opts[:caveat],
      rising: Keyword.get(opts, :rising, false),
      scale: scale,
      goal: goal,
      far: opts[:far],
      band: opts[:band],
      band_label: opts[:band_label],
      now: now
    }
end
