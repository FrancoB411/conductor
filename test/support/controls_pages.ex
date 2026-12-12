defmodule ConductorWeb.ControlsPages do
  @moduledoc """
  Saves the Controls page (conductor#203) in each state of the read-only page: `start` (the start values, before the
  first save and the first pass), `saved` (a saved limit, with Cards that wait), `moved` (Conductor lowered the limit
  by the change failure rate) and `error` (the StateKeeper does not answer). The approved design
  `test/visual/designs/controls.html` is a form; the page shows its panels without the form, so each state of the page
  stands next to a state of the design (`design_state/1`).

  The real LiveView draws each page (`ConductorWeb.ControlsLive.render/1`) from what `StateKeeper.controls/0` would
  give in that state, so the picture shows the built page, not a copy of it. Each page loads the app's stylesheet, so
  the static server of `test/visual/serve.mjs` serves it next to the story pages of `Conductor.StoryPages`.
  `test/visual/controls.spec.mjs` takes the pictures. Run it after `Conductor.StoryPages.save/0`, which empties the
  folder.
  """

  @doc "The folder of the saved pages: the folder of the story pages (`Conductor.StoryPages.out/0`)."
  def out, do: Path.expand("../visual/out/stories", __DIR__)

  @doc "Each state of the page, in order: its name, and what `StateKeeper.controls/0` gave (nil for an error)."
  def states,
    do: [
      %{state: "start", controls: start()},
      %{state: "saved", controls: saved()},
      %{state: "moved", controls: moved()},
      %{state: "error", controls: nil}
    ]

  @doc "The state of the approved design that each state of the page stands next to."
  def design_state("start"), do: "empty"
  def design_state("saved"), do: "saved"
  def design_state("moved"), do: "saved"
  def design_state("error"), do: "error"

  @doc """
  Saves the page of each state as `controls-<state>.html`, with the app's stylesheet, and writes `controls.json`, the
  list of the pages. Gives that list.
  """
  def save do
    # The stylesheet that `mix tailwind conductor` built, at the path that the page loads.
    css = Path.join(out(), "assets/css/app.css")
    File.mkdir_p!(Path.dirname(css))
    File.cp!(Path.expand("../../priv/static/assets/css/app.css", __DIR__), css)

    pages =
      for %{state: state, controls: controls} <- states() do
        file = "controls-#{state}.html"
        File.write!(Path.join(out(), file), page(controls))
        %{state: state, file: file}
      end

    index = %{pages: pages}
    File.write!(Path.join(out(), "controls.json"), Jason.encode!(index))
    index
  end

  # The whole page, as the root layout and the LiveView draw it, on the dark theme.
  defp page(controls) do
    body =
      %{controls: controls, error?: is_nil(controls), menu_open: false, __changed__: nil}
      |> ConductorWeb.ControlsLive.render()
      |> Phoenix.LiveViewTest.rendered_to_string()

    """
    <!DOCTYPE html>
    <html lang="en" data-theme="dark">
      <head>
        <meta charset="utf-8" />
        <meta name="viewport" content="width=device-width, initial-scale=1" />
        <title>Controls · Conductor</title>
        <link rel="stylesheet" href="/assets/css/app.css" />
      </head>
      <body>#{body}</body>
    </html>
    """
  end

  # What `StateKeeper.controls/0` gives in each state, with the start values of `Conductor.Core.EngineerLimit`: the
  # limit 6, the maximum 6, and the thresholds 10% and 25%. A page may not call the Core, so the values are written out.

  # A new Conductor: no saved Setting, no pass yet, and no week with a merge.
  defp start,
    do: %{
      settings: settings(6),
      saved?: false,
      change: nil,
      rate: %{period: nil, rate: nil},
      percent: nil,
      side: nil,
      running: nil,
      waiting: nil
    }

  # The Owner saved the limit 2; the newest week is between the thresholds, and 3 Cards wait.
  defp saved,
    do: %{
      start()
      | settings: settings(2),
        saved?: true,
        rate: %{period: "2026-W49", rate: 0.12},
        percent: 12,
        side: :between,
        running: 2,
        waiting: 3
    }

  # Conductor lowered the limit from 6 to 5 by the rate of 2026-W49, in the words of `EngineerLimit.follow/3`.
  defp moved,
    do: %{
      start()
      | settings: settings(5),
        saved?: true,
        change:
          "Conductor lowered the limit from 6 to 5: the change failure rate of 2026-W49 was 40%.",
        rate: %{period: "2026-W49", rate: 0.4},
        percent: 40,
        side: :over,
        running: 5,
        waiting: 1
    }

  defp settings(limit),
    do: %{
      "max_running_cards" => limit,
      "max_engineers" => 6,
      "rate_up_below" => 10,
      "rate_down_above" => 25,
      "schedulers_per_engineer" => 4,
      "heavy_runs_at_once" => 3
    }
end
