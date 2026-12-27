defmodule ConductorWeb.ProgressMeasures do
  @moduledoc """
  The ten Performance measures of the Progress page over the last 24 hours (conductor#182, conductor#581,
  conductor#582, conductor#611, conductor#619). It gives them in the words and numbers of the `measure` part of
  `ConductorWeb.ScreenComponents`.

  For each measure of `Conductor.Core.Measures`, it gives these items:

    * its label and its section, Speed or Reliability;
    * its value and unit at the hour of the read, and its note;
    * its chart over the hours of the window: the value, the state and the label of each hour, and the normal band.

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

  alias ConductorWeb.CapacityMeasures

  # Each measure of `Conductor.Core.Measures`, in its order. Each row holds its label and its section. Then it holds
  # how its value meets the Owner's target (`:at_least`, `:at_most` or `:under`). It ends with its normal band, in the
  # units of its value.
  @labels [
    {"cards_merged", "Cards merged per hour", "Speed", :at_least, {1, 3.5}},
    {"queue_wait", "Wait for an Engineer", "Speed", :under, {0, 1800}},
    {"build_to_merge", "Build to merge", "Speed", :under, {3600, 7200}},
    {"ci_rounds", "CI rounds per Card", "Speed", :at_most, {1, 3}},
    {"ci_round_minutes", "Minutes per CI round", "Speed", :under, {2, 6}},
    {"page_load", "Page load (p90)", "Speed", :under, {0.3, 1.5}},
    {"delays", "Delays that wait on you", "Reliability", :at_most, {0, 1}},
    {"change_failure_rate", "Change failure rate", "Reliability", :under, {0, 0.15}},
    {"owner_messages_per_card", "Owner messages per Card", "Reliability", :under, {0, 1}},
    {"rule_breaks_per_100", "Rule breaks per 100 sentences", "Reliability", :under, {0, 2}}
  ]

  # Far off goal: a value past this line is red.
  @far %{
    "queue_wait" => {:over, 2 * 3600},
    "build_to_merge" => {:over, 4 * 3600},
    "ci_rounds" => {:over, 5},
    "ci_round_minutes" => {:over, 10},
    "page_load" => {:over, 5},
    "delays" => {:at_least, 3},
    "change_failure_rate" => {:over, 0.25},
    "owner_messages_per_card" => {:over, 2},
    "rule_breaks_per_100" => {:over, 4}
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
      next: "queue_wait",
      caveat: nil
    },
    "queue_wait" => %{
      counts:
        "How long a Card waits in the Build queue for a free Engineer. Half of the merged Cards waited less.",
      scale: 3 * 3600,
      red: [
        "More Cards are in Build than the Engineer limit allows.",
        "The running Cards take long, so no slot gets free."
      ],
      next: "build_to_merge",
      caveat: nil
    },
    "build_to_merge" => %{
      counts:
        "The time from the first start of a Card’s Engineer to its merge, without its wait in the Build queue. " <>
          "Half of the merged Cards took less.",
      scale: 6 * 3600,
      red: [
        "Cards go round CI and review many times.",
        "Each CI round is slow.",
        "Cards wait for your merge or answer."
      ],
      next: "ci_rounds",
      caveat: nil
    },
    "ci_rounds" => %{
      counts: "How many times a merged Card waited on a CI run, on average.",
      scale: 8,
      red: [
        "The code review or CI fails, and the Engineer pushes again.",
        "Master moves, so Conductor updates the branch and CI runs again."
      ],
      next: "ci_round_minutes",
      caveat: nil
    },
    "ci_round_minutes" => %{
      counts: "The minutes that a Card waits on one CI run. 9 of 10 rounds are faster.",
      scale: 15,
      red: [
        "One CI job grew.",
        "The runner queue is full, so jobs wait for a slot."
      ],
      next: "ci_rounds",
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
      counts:
        "The Stops that passed their time budget, each hour, and that only you can end. " <>
          "A Stop that CI, an Engineer or the TechLead ends does not count.",
      scale: 5,
      red: [
        "An Irreversible Card waits for your approval.",
        "A permission dialog waits for your answer.",
        "A Card waits on a blocker that you keep in Draft."
      ],
      next: :owner_to_do,
      caveat: nil
    },
    "change_failure_rate" => %{
      counts:
        "The share of merges that failed: the Deploy failed or rolled back, a smoke test went red, " <>
          "or the next nightly run of master went red.",
      scale: 0.4,
      red: [
        "A merge broke master, and the nightly run found it.",
        "A Deploy failed its build or its smoke test.",
        "The new copy crashed, and Conductor rolled back."
      ],
      next: "cards_merged",
      caveat:
        "The nightly run tests master once a day, so a merge of today can still fail tonight. " <>
          "A red nightly run counts each merge since the run before it."
    },
    "owner_messages_per_card" => %{
      counts: "The lines you typed to the TechLead, per merged Card.",
      scale: 4,
      red: ["Cards need your decisions.", "The TechLead asks you too much."],
      next: :owner_to_do,
      caveat:
        "It counts every line you type, design talk too. A night of design talk raises it, though no Card needed you."
    },
    "rule_breaks_per_100" => %{
      counts:
        "How many times the TechLead and the Engineers break a writing rule, per 100 sentences of their replies, " <>
          "Cards and comments.",
      scale: 10,
      red: [
        "A writer writes a sentence of more than 25 words.",
        "A writer names a Card by its number, without its title."
      ],
      next: "owner_messages_per_card",
      caveat:
        "Conductor counts the breaks of two exact rules only. A writer can keep both rules and still write a text " <>
          "that is hard to read. Conductor counts the chat replies of the TechLead, not those of an Engineer."
    }
  }

  # The labels of the axis, by the hour on the Owner's clock (conductor#619).
  @clock %{0 => "12 AM", 6 => "6 AM", 12 => "12 PM", 18 => "6 PM"}

  # "Cards merged per hour" is on goal at each hour before this one.
  @merges_from_hour 9

  @doc """
  Every tile of the sections of the tray: the ten measures of `today`, then the six charts of `capacity`
  (`ConductorWeb.CapacityMeasures`, conductor#732), nil before their first read.
  """
  @spec of(%{period: String.t() | nil, hours: [map()]}, map() | nil) :: [map()]
  def of(today, capacity) do
    measures = ten(today)
    labels = if capacity, do: Enum.map(capacity.hours, &@clock[&1]), else: []

    measures ++
      for(
        tile <- CapacityMeasures.of(capacity, length(measures) + 1),
        do: Map.put(tile, :labels, labels)
      )
  end

  # The ten measures of `today`, the window of the last 24 hours and its hours, the oldest first. Each measure has its
  # value at the newest hour, and the value, the state and the axis label of each hour. A measure with no value
  # at the newest hour is "not measured". Each measure of an unread window, with no hour, is `loading`. `tile` is the
  # place of the measure on the page, from 1, after "Cards done per day" (`ConductorWeb.CardsPerDay`).
  defp ten(%{hours: hours} = today) do
    newest = List.last(hours) || %{measures: []}

    labels = Enum.map(hours, &@clock[&1.hour])

    for {label, tile} <- Enum.with_index(@labels, 1),
        do: label |> measure(tile, newest, today) |> Map.put(:labels, labels)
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

  defp note(name, now, unit, _sum, goal) when name in ~w(queue_wait build_to_merge),
    do: "#{now} #{unit} median now · #{goal}"

  defp note("ci_round_minutes", now, unit, _sum, goal), do: "#{now} #{unit} p90 now · #{goal}"

  # Conductor keeps the page loads of today only, so the note says so.
  defp note("page_load", now, unit, _sum, goal),
    do: "#{now} #{unit} p90 this hour · #{goal} · today"

  defp note("change_failure_rate", now, _unit, _sum, goal),
    do: "#{now}% of merges in 24 h · #{goal}"

  defp note(per_card, now, _unit, _sum, goal)
       when per_card in ~w(ci_rounds owner_messages_per_card),
       do: "#{now} per Card now · #{goal}"

  defp note("rule_breaks_per_100", now, _unit, _sum, goal),
    do: "#{now} per 100 sentences in 24 h · #{goal}"

  defp sum(values), do: values |> Enum.reject(&is_nil/1) |> Enum.sum() |> decimal()

  defp goal(:at_least, {target, unit}), do: "#{target}+#{unit}"
  defp goal(:at_most, {target, unit}), do: "#{target}#{unit}"
  defp goal(:under, {target, ""}), do: "under #{target}"
  defp goal(:under, {target, "%"}), do: "under #{target}%"
  defp goal(:under, {target, unit}), do: "under #{target} #{unit}"

  defp number(value) when is_number(value), do: value
  defp number(_value), do: nil

  # A value as its number and its unit.
  defp value(name, seconds) when name in ~w(queue_wait build_to_merge), do: span(seconds)
  defp value("cards_merged", n), do: {decimal(n), "/h"}
  defp value("ci_round_minutes", minutes), do: {decimal(minutes), "min"}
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
