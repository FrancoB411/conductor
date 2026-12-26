defmodule ConductorWeb.CapacityMeasures do
  @moduledoc """
  The six charts of the section Capacity of the Progress page (conductor#732), in the words and numbers of the `measure`
  part of `ConductorWeb.ScreenComponents`. The section says why CI is slow: its places are full, the CPU is full, or
  something else is.

  It computes no value, and holds no budget. The values, the states and the budgets come from the one Query of the
  charts (`Queries.Performance.capacity/1`).

  A chart is green under its warning level, amber from it on, and red past its budget. Those are the lines at which the
  TechLead and the Owner hear of a capacity signal. "CI places in use" has no goal, so it is always green: full places
  cost nothing while no job waits.
  """

  @wait {"Wait for a CI place", "#measure-ci_wait"}
  @places {"CI places in use", "#measure-ci_places"}

  # Each chart in the order of the page: its name, its label, how its note names the value of now, the end of the scale
  # of its info pop-up, and the words of that pop-up. The scale of the CI places ends at their count.
  @charts [
    {"ci_places", "CI places in use", "in the last hour", nil,
     %{
       counts:
         "How many places of the CI runner a job held, on average over each hour. Full places are fine while no job waits, so this chart has no goal.",
       red: [],
       next: @wait
     }},
    {"ci_wait", "Wait for a CI place", "p90 in the last hour", 15,
     %{
       counts:
         "How long a CI job that could start waited for a free place, by the hour of its start. 9 of 10 jobs waited less.",
       red: ["All CI places are in use.", "The CI runner takes no job."],
       next: @places
     }},
    {"cpu_busy", "CPU busy", "average of the last hour", 100,
     %{
       counts:
         "How busy the CPU of the workstation was, on average over each hour. The Engineers and CI share it.",
       red: ["Many Engineers and CI jobs run at the same time.", "One process does not end."],
       next: {"Minutes per CI round", "#measure-ci_round_minutes"}
     }},
    {"memory_workstation", "Memory used, workstation", "average of the last hour", 100,
     %{
       counts: "The used share of the workstation’s memory, on average over each hour.",
       red: ["Many Engineers and CI jobs run at the same time.", "One process keeps its memory."],
       next: @places
     }},
    {"memory_server", "Memory used, server", "average of the last hour", 100,
     %{
       counts: "The used share of the server’s memory, on average over each hour.",
       red: ["One container grew.", "The server runs too many containers."],
       next: {"Disk used, server", "#measure-disk_server"}
     }},
    {"disk_server", "Disk used, server", "now", 100,
     %{
       counts: "The used share of the server’s fullest disk, at the end of each hour.",
       red: ["Old images, logs or backups stay on the disk."],
       next: {"Memory used, server", "#measure-memory_server"}
     }}
  ]

  @states %{nil: :idle, ok: :success, warn: :warning, over: :error}

  @doc """
  The six tiles of `capacity`, the hours and the charts of the Query, or nil before the first read. `tile` is the place
  of the first one on the page. It gives the assigns of `ConductorWeb.ScreenComponents.measure/1`, without the labels
  of the axis (`ConductorWeb.ProgressMeasures.of/2`).
  """
  @spec of(%{hours: [0..23], charts: [map()]} | nil, pos_integer()) :: [map()]
  def of(capacity, tile) do
    for {{name, _label, _now, _scale, _words} = row, tile} <- Enum.with_index(@charts, tile),
        do: row |> tile(chart(capacity, name)) |> Map.put(:tile, tile)
  end

  # Before the first read, each chart loads.
  defp chart(nil, _name),
    do: %{values: [], states: [], budget: nil, warn_from: nil, places: nil, loading?: true}

  defp chart(%{charts: charts}, name), do: Enum.find(charts, &(&1.name == name))

  defp tile({name, label, now, _scale, _words} = row, chart) do
    number = List.last(chart.values)
    {value, unit} = shown(name, number, chart)

    %{
      id: "measure-" <> name,
      label: label,
      group: "Capacity",
      value: value,
      unit: unit,
      measured: number != nil,
      loading: chart.loading?,
      detail: detail(name, number, now, chart),
      values: chart.values,
      states: Enum.map(chart.states, &@states[&1]),
      state: @states[List.last(chart.states)],
      info: info(row, number, chart)
    }
  end

  # The note under the chart: the value of now, and the goal or the budget.
  defp detail(_name, _number, _now, %{loading?: true}), do: ""
  defp detail(_name, nil, _now, _chart), do: "no value in the last hour"

  defp detail("ci_places" = name, number, now, chart),
    do: "#{text(name, number, chart)} #{now} · no goal"

  defp detail("ci_wait" = name, number, now, chart),
    do: "#{text(name, number, chart)} #{now} · goal under #{text(name, chart.budget, chart)}"

  defp detail(name, number, now, chart),
    do: "#{text(name, number, chart)} #{now} · budget #{text(name, chart.budget, chart)}"

  defp info({name, _label, _now, scale, words}, number, chart),
    do:
      Map.merge(words, %{
        scale: labeled(name, scale || chart.places || 1, chart),
        goal: labeled(name, chart.budget, chart),
        goal_word: if(name == "ci_wait", do: "goal", else: "budget"),
        warn_from: chart.warn_from,
        far: chart.budget,
        rising: false,
        band: nil,
        band_label: nil,
        now: labeled(name, number, chart),
        caveat: nil
      })

  # A number and its label, or nil.
  defp labeled(_name, nil, _chart), do: nil
  defp labeled(name, number, chart), do: {number, text(name, number, chart)}

  defp text(name, number, chart) do
    case shown(name, number, chart) do
      {value, "%"} -> value <> "%"
      {value, unit} -> value <> " " <> unit
    end
  end

  # A value and its unit, with one decimal at most.
  defp shown(_name, nil, _chart), do: {nil, nil}
  defp shown("ci_places", number, chart), do: {decimal(number), "of #{chart.places}"}
  defp shown("ci_wait", number, _chart), do: {decimal(number), "min"}
  defp shown(_name, number, _chart), do: {decimal(number), "%"}

  defp decimal(number),
    do: String.replace_suffix(:erlang.float_to_binary(number * 1.0, decimals: 1), ".0", "")
end
