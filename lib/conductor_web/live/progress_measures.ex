defmodule ConductorWeb.ProgressMeasures do
  @moduledoc """
  The seven Performance measures of the Progress page over the last 24 hours (conductor#182, conductor#581,
  conductor#582, conductor#611, conductor#619). It gives them in the words and numbers of the `measure` part of
  `ConductorWeb.ScreenComponents`.

  For each measure of `Conductor.Core.Measures`, it gives these items:

    * its label and its section, Speed or Reliability;
    * its value and unit at the hour of the read, and its note;
    * its chart over the hours of the window: the value, the state and the Owner's clock hour of each hour, and the
      normal band.

  Each measure also has its `info`, the words and the numbers of its info pop-up (conductor#645,
  `ScreenComponents.measure_info/1`): what it counts, its scale end, its goal, its far line, its normal band and its
  value of now, its usual causes of red, the chart to read next, and its caveat of weak data, if any.

  It also gives the count of the Cards merged today: the sum of the hours of "Cards merged per hour" from the Owner's
  midnight. It computes no measure. The values come from the one Query of the window (`Queries.Performance.today/1`).

  A window with no hour is unread: no Sensor read it since the start of Conductor, as after a start or a Deploy. "A
  value that no Sensor read since the start is unknown, not empty" (conductor#685, after the rule of conductor#649). So
  each measure of an unread window is `loading`, with no value and no note, and the count of the Cards merged today is
  `:loading`, not 0. "not measured" is only for a measure that a read window holds no value of.

  The state of an hour is `:success` on the Owner's goal, `:warning` off goal, and `:error` far off goal. The lines of
  far off goal come from the approved mockup (`test/visual/designs/progress-motion.html`, item 8). An hour with no value is `:idle`.
  "Cards merged per hour" is on goal at each hour before 9 AM on the Owner's clock. So a quiet night is no hour off
  goal.
  """

  # Each measure of `Conductor.Core.Measures`, in its order. Each row holds its label and its section. Then it holds
  # how its value meets the Owner's target (`:at_least`, `:at_most` or `:under`). It ends with its normal band, in the
  # units of its value.
  @labels [
    {"cards_merged", "Cards merged per hour", "Speed", :at_least, {1, 3.5}},
    {"lead_time", "Lead time (Build to merge)", "Speed", :under, {5400, 11_520}},
    {"ci_wait", "CI wait per Card (p90)", "Speed", :under, {300, 1080}},
    {"page_load", "Page load (p90)", "Speed", :under, {0.3, 1.5}},
    {"delays", "Delays (Stops past budget)", "Reliability", :at_most, {0, 1}},
    {"change_failure_rate", "Change failure rate", "Reliability", :under, {0, 0.15}},
    {"owner_messages_per_card", "Owner messages per Card", "Reliability", :under, {0, 1}}
  ]

  # Far off goal: a value past this line is red.
  @far %{
    "lead_time" => {:over, 5 * 3600},
    "ci_wait" => {:over, 30 * 60},
    "page_load" => {:over, 5},
    "delays" => {:at_least, 3},
    "change_failure_rate" => {:over, 0.25},
    "owner_messages_per_card" => {:over, 2}
  }

  # The info pop-up of each measure (conductor#645), in the words of the design that the Owner approved, "Progress
  # chart info pop-up": what it counts, the end of the scale of its bar in the units of its value, its usual causes of
  # red, the chart to read next (a measure, or the Owner's to-do list), and its caveat of weak data, or nil. A caveat
  # goes away when the measure that it describes is fixed.
  @info %{
    "cards_merged" => %{
      counts: "How many Cards Gitea merged in each hour.",
      scale: 4,
      red: [
        "Engineers wait for a free slot.",
        "Cards go round CI and review many times.",
        "Cards wait for your merge or answer."
      ],
      next: "lead_time",
      caveat: nil
    },
    "lead_time" => %{
      counts: "The median time from a Card’s first move into Build to its merge.",
      scale: 8 * 3600,
      red: [
        "Cards wait “on deck” for a free Engineer slot.",
        "Cards go round CI and review many times.",
        "Cards wait for your merge or answer."
      ],
      next: "ci_wait",
      caveat:
        "The clock starts when a Card enters Build, so the time it waits for an Engineer counts as work. " <>
          "A split into waiting, work and waiting on you is planned."
    },
    "ci_wait" => %{
      counts:
        "All the minutes one Card waited on CI, over all its rounds. 9 of 10 merged Cards waited less.",
      scale: 3600,
      red: [
        "Too many rounds: failed reviews, re-pushes, hand merges.",
        "Slow CI runs: one job grew.",
        "A full runner queue: jobs wait for a slot."
      ],
      next: "delays",
      caveat: nil
    },
    "page_load" => %{
      counts: "The seconds each page takes to load its data. 9 of 10 loads are faster.",
      scale: 6,
      red: ["A Query reads too much data.", "The server is overloaded."],
      next: "delays",
      caveat: nil
    },
    "delays" => %{
      counts: "The Stops that passed their time budget, each hour.",
      scale: 5,
      red: [
        "A Card waits on you.",
        "An Engineer or CI is stuck.",
        "Conductor raised a false alarm."
      ],
      next: :owner_to_do,
      caveat:
        "About 85% of Delays this week were false alarms: waits that clear by themselves, or one per Card for " <>
          "one shared cause. The alert cleanup will fix this count."
    },
    "change_failure_rate" => %{
      counts: "The share of merges whose commit on master shows red CI.",
      scale: 0.4,
      red: ["A merge broke master.", "A Deploy failed or rolled back."],
      next: "delays",
      caveat:
        "Only the nightly run tests master, so about 1 merge in 24 gets a result. 0% here means “not measured”. " <>
          "Planned: also count failed Deploys, RollBacks and red smoke tests."
    },
    "owner_messages_per_card" => %{
      counts: "The lines you typed to the TechLead, per merged Card.",
      scale: 4,
      red: ["Cards need your decisions.", "The TechLead asks you too much."],
      next: :owner_to_do,
      caveat:
        "It counts every line you type, design talk too. A night of design talk raises it, though no Card needed you."
    }
  }

  # "Cards merged per hour" is on goal at each hour before this one.
  @merges_from_hour 9

  @doc """
  The seven measures of `today`, the window of the last 24 hours and its hours, the oldest first. Each measure has its
  value at the newest hour, and the value, the state and the Owner's clock hour of each hour. A measure with no value
  at the newest hour is "not measured". Each measure of an unread window, with no hour, is `loading`. `tile` is the
  place of the measure on the page, from 0.
  """
  @spec of(%{period: String.t() | nil, hours: [map()]}) :: [map()]
  def of(%{hours: hours} = today) do
    newest = List.last(hours) || %{measures: []}

    clock = Enum.map(hours, & &1.hour)

    for {label, tile} <- Enum.with_index(@labels),
        do: label |> measure(tile, newest, today) |> Map.put(:clock, clock)
  end

  @doc """
  The Cards merged today. It sums "Cards merged per hour" over the hours from the Owner's midnight to now. Midnight is
  the newest hour at 12 AM. `:loading` for an unread window, with no hour.
  """
  @spec merged_today(%{hours: [map()]}) :: non_neg_integer() | :loading
  def merged_today(%{hours: []}), do: :loading

  def merged_today(%{hours: hours}),
    do:
      hours
      |> since_midnight()
      |> line("cards_merged")
      |> Enum.reject(&is_nil/1)
      |> Enum.sum()
      |> round()

  # The hours from the newest one at 12 AM on the Owner's clock. A window of 24 hours always holds one hour at 12 AM,
  # except at the last hour of a day of 25 hours. Then each hour of the window is in that day, so it gives each hour.
  # Only the 12 AM hour of that day falls before the window.
  defp since_midnight(hours) do
    case hours |> Enum.reverse() |> Enum.find_index(&(&1.hour == 0)) do
      nil -> hours
      back -> Enum.take(hours, -(back + 1))
    end
  end

  # One measure of the tray, from its label and the newest hour.
  defp measure({name, label, group, meets, band} = row, tile, newest, today) do
    measure = Enum.find(newest.measures, &(&1.name == name))
    number = measure && number(measure.value)
    values = line(today.hours, name)
    states = states(name, meets, values, today.hours)
    {value, unit} = shown(name, number)

    %{
      id: "measure-" <> name,
      tile: tile,
      label: label,
      group: group,
      value: value,
      unit: unit,
      measured: number != nil,
      loading: today.hours == [],
      detail:
        detail(today, measure && number, %{
          name: name,
          meets: meets,
          values: values,
          measure: measure
        }),
      values: values,
      states: states,
      band: band,
      state: if(number == nil, do: :idle, else: List.last(states)),
      info: info(row, number, today.hours)
    }
  end

  # The Owner's target of `name` at the newest hour that holds it: the goal of the info pop-up.
  defp latest_target(hours, name),
    do: hours |> Enum.reverse() |> Enum.find_value(&target(&1, name))

  # The info pop-up of one measure: the words of `@info`, and the numbers of its bar with their labels.
  defp info({name, _label, _group, meets, {low, high}}, number, hours) do
    words = @info[name]

    Map.merge(words, %{
      next: next(words.next),
      rising: meets == :at_least,
      scale: labeled(name, words.scale),
      goal: labeled(name, latest_target(hours, name)),
      far: far_line(@far[name]),
      band: {low, high},
      band_label: band_label(value(name, low), value(name, high)),
      now: labeled(name, number)
    })
  end

  # A number of `name` and its label, or nil.
  defp labeled(_name, nil), do: nil
  defp labeled(name, number), do: {number, label(value(name, number))}

  # The chart to read next: its label and the id of its tile, or the Owner's to-do list.
  defp next(:owner_to_do), do: {"Needs you", "#owner-to-do"}

  defp next(name) do
    {^name, label, _group, _meets, _band} = List.keyfind(@labels, name, 0)
    {label, "#measure-" <> name}
  end

  defp far_line(nil), do: nil
  defp far_line({_side, line}), do: line

  # The band, with one unit when both ends share it: "5 to 18 min".
  defp band_label({low, low_unit}, {high, unit}),
    do:
      if(low_unit == unit, do: low, else: label({low, low_unit})) <> " to " <> label({high, unit})

  # A value and its unit as one label: "2/h", "15%", "2.5 h" or "1".
  defp label({n, unit}) when unit in ["", "%", "/h"], do: n <> unit
  defp label({n, unit}), do: n <> " " <> unit

  defp shown(_name, nil), do: {nil, nil}
  defp shown(name, number), do: value(name, number)

  # The number of `name` at each hour of `hours`: nil for an hour with no value.
  defp line(hours, name) do
    for hour <- hours do
      Enum.find_value(hour.measures, fn m -> m.name == name && number(m.value) end)
    end
  end

  # The state of each hour: on goal, off goal or far off goal; idle with no value.
  defp states(name, meets, values, hours) do
    for {value, point} <- Enum.zip(values, hours),
        do: state(name, meets, value, target(point, name), point.hour)
  end

  defp target(hour, name),
    do: Enum.find_value(hour.measures, fn m -> m.name == name && m.target end)

  defp state(_name, _meets, nil, _target, _hour), do: :idle

  defp state("cards_merged", _meets, _n, _target, hour) when hour < @merges_from_hour,
    do: :success

  defp state(name, meets, n, target, _hour) do
    cond do
      far?(@far[name], n) -> :error
      on_target?(n, target, meets) -> :success
      true -> :warning
    end
  end

  defp far?(nil, _n), do: false
  defp far?({:over, line}, n), do: n > line
  defp far?({:at_least, line}, n), do: n >= line

  defp on_target?(n, target, :at_least), do: n >= target
  defp on_target?(n, target, :at_most), do: n <= target
  defp on_target?(n, target, :under), do: n < target

  # The note under the chart: the value of now, the sum of a count over the window, and the Owner's goal.
  # An unread window has no note: the tile says that it loads.
  defp detail(%{hours: []}, _number, _of), do: ""
  defp detail(_today, nil, _of), do: "no value in 24 h"

  defp detail(_today, number, %{name: name, meets: meets, values: values, measure: measure}) do
    {now, unit} = value(name, number)
    note(name, now, unit, sum(values), "goal #{goal(meets, value(name, measure.target))}")
  end

  defp note(count, now, _unit, sum, goal) when count in ~w(cards_merged delays),
    do: "#{now} this hour · #{sum} in 24 h · #{goal}"

  defp note("lead_time", now, unit, _sum, goal), do: "#{now} #{unit} median now · #{goal}"
  defp note("ci_wait", now, unit, _sum, goal), do: "#{now} #{unit} p90 now · #{goal}"

  # Conductor keeps the page loads of today only, so the note says so.
  defp note("page_load", now, unit, _sum, goal),
    do: "#{now} #{unit} p90 this hour · #{goal} · today"

  defp note("change_failure_rate", now, _unit, _sum, goal),
    do: "#{now}% of merges in 24 h · #{goal}"

  defp note("owner_messages_per_card", now, _unit, _sum, goal),
    do: "#{now} per Card now · #{goal}"

  defp sum(values), do: values |> Enum.reject(&is_nil/1) |> Enum.sum() |> decimal()

  defp goal(:at_least, {target, unit}), do: "#{target}+#{unit}"
  defp goal(:at_most, {target, unit}), do: "#{target}#{unit}"
  defp goal(:under, {target, ""}), do: "under #{target}"
  defp goal(:under, {target, "%"}), do: "under #{target}%"
  defp goal(:under, {target, unit}), do: "under #{target} #{unit}"

  defp number(value) when is_number(value), do: value
  defp number(_value), do: nil

  # A value as its number and its unit.
  defp value(name, seconds) when name in ~w(lead_time ci_wait), do: span(seconds)
  defp value("cards_merged", n), do: {decimal(n), "/h"}
  defp value("page_load", seconds), do: {decimal(seconds), "s"}
  defp value("change_failure_rate", n), do: {decimal(n * 100), "%"}
  defp value(_name, n), do: {decimal(n), ""}

  # A time as its largest unit: days, hours or minutes, with one decimal at most.
  defp span(seconds) when seconds >= 86_400, do: {decimal(seconds / 86_400), "d"}
  defp span(seconds) when seconds >= 3600, do: {decimal(seconds / 3600), "h"}
  defp span(seconds), do: {Integer.to_string(div(round(seconds), 60)), "min"}

  defp decimal(n) when is_integer(n), do: Integer.to_string(n)

  defp decimal(n) do
    rounded = Float.round(n * 1.0, 1)

    if rounded == trunc(rounded),
      do: Integer.to_string(trunc(rounded)),
      else: Float.to_string(rounded)
  end
end
