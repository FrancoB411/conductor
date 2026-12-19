defmodule ConductorWeb.ProgressMeasures do
  @moduledoc """
  Today's six Performance measures of the Progress page (conductor#182, conductor#581) in the words and numbers of the
  `measure` part of `ConductorWeb.ScreenComponents`: for each measure of `Conductor.Core.Measures`, its label, its goal
  (Speed or Reliability), its value at the hour of the read, its line over today's hours, the Owner's target and
  whether the value meets it. It computes no measure: the values come from the one Query of today
  (`Queries.Performance.today/1`).
  """

  # The label of each measure of `Conductor.Core.Measures`, in its order, its goal, and how its value meets the
  # Owner's target: `:at_least`, `:at_most` or `:under`.
  @labels [
    {"cards_merged", "Cards merged per hour", "Speed", :at_least},
    {"lead_time", "Lead time", "Speed", :under},
    {"ci_wait", "CI wait per Card (p90)", "Speed", :under},
    {"delays", "Delays", "Reliability", :at_most},
    {"change_failure_rate", "Change failure rate", "Reliability", :under},
    {"owner_messages_per_card", "Owner messages per Card", "Reliability", :under}
  ]

  @doc """
  The six measures of `today`, the Owner's day and its hours, the oldest first: each with its value at the newest hour
  and its line over the hours. A measure with no value at the newest hour is "not measured", and its line holds only
  the hours with a value.
  """
  @spec of(%{period: String.t() | nil, hours: [map()]}) :: [map()]
  def of(%{hours: hours} = today) do
    newest = List.last(hours) || %{measures: []}

    for label <- @labels, do: measure(label, newest, today)
  end

  # One measure of the tray, from its label and the newest hour.
  defp measure({name, label, goal, meets}, newest, today) do
    measure = Enum.find(newest.measures, &(&1.name == name))
    number = measure && number(measure.value)

    %{
      dom_id: "measure-" <> name,
      label: label,
      group: goal,
      value: shown(name, number),
      measured: number != nil,
      detail: detail(name, measure, meets, today),
      values: line(today.hours, name),
      state: on_target(number, measure, meets)
    }
  end

  defp shown(_name, nil), do: nil
  defp shown(name, number), do: value(name, number)

  # The numbers of `name` over `hours`: one for each hour with a value.
  defp line(hours, name),
    do:
      for(hour <- hours, m <- hour.measures, m.name == name, n = number(m.value), n != nil, do: n)

  defp detail(_name, _measure, _meets, %{hours: []}), do: "not counted yet today"
  defp detail(_name, nil, _meets, _today), do: "today"

  defp detail(name, %{target: target}, meets, _today),
    do: "goal #{goal(meets, value(name, target))} · today"

  defp goal(:at_least, target), do: "#{target} or more"
  defp goal(:at_most, target), do: target
  defp goal(:under, target), do: "under #{target}"

  defp on_target(nil, _measure, _meets), do: :idle
  defp on_target(n, %{target: target}, :at_least), do: state(n >= target)
  defp on_target(n, %{target: target}, :at_most), do: state(n <= target)
  defp on_target(n, %{target: target}, :under), do: state(n < target)

  defp state(true), do: :success
  defp state(false), do: :warning

  defp number(value) when is_number(value), do: value
  defp number(_value), do: nil

  defp value(name, seconds) when name in ~w(lead_time ci_wait), do: span(seconds)
  defp value("change_failure_rate", n), do: "#{decimal(n * 100)}%"
  defp value(_name, n), do: decimal(n)

  # A time as its largest unit: days, hours or minutes, with one decimal at most.
  defp span(seconds) when seconds >= 86_400, do: "#{decimal(seconds / 86_400)} d"
  defp span(seconds) when seconds >= 3600, do: "#{decimal(seconds / 3600)} h"
  defp span(seconds), do: "#{div(round(seconds), 60)} min"

  defp decimal(n) when is_integer(n), do: Integer.to_string(n)

  defp decimal(n) do
    rounded = Float.round(n * 1.0, 1)

    if rounded == trunc(rounded),
      do: Integer.to_string(trunc(rounded)),
      else: Float.to_string(rounded)
  end
end
