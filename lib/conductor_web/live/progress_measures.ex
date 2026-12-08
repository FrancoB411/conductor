defmodule ConductorWeb.ProgressMeasures do
  @moduledoc """
  The nine Performance measures of the Progress page (conductor#182) in the words and numbers of the `measure` part
  of `ConductorWeb.ScreenComponents`: for each measure of `Conductor.Core.Measures`, its label, its goal (Speed or
  Reliability), its newest value, its line over the weeks, and its target. It computes no measure: the values come from
  the measures Query of each week (`Queries.Performance.weeks/2`).
  """

  # The label of each measure of `Conductor.Core.Measures`, in its order.
  @labels [
    {"lead_time", "Lead time"},
    {"deploy_frequency", "Deploy frequency"},
    {"change_failure_rate", "Change failure rate"},
    {"time_to_restore", "Time to restore"},
    {"owner_touches_per_card", "Owner touches per card"},
    {"tokens_per_card", "Tokens per card"},
    {"owner_messages_per_card", "Owner messages per card"},
    {"owner_moves", "Owner moves"},
    {"owner_merges", "Owner merges"}
  ]

  @doc """
  The nine measures of `weeks`, the measures of each week, the oldest first: each with its newest value and its line
  over the weeks. A measure with no value in the newest week is "not measured", and its line holds only the weeks with a
  value.
  """
  @spec of([%{period: String.t(), measures: [map()]}]) :: [map()]
  def of(weeks) do
    newest = List.last(weeks) || %{period: nil, measures: []}

    for {name, label} <- @labels do
      measure = Enum.find(newest.measures, &(&1.name == name))

      %{
        dom_id: "measure-" <> name,
        label: label,
        group: goal(name, measure),
        value: measure && value(name, measure.value),
        measured: measure != nil and number(measure.value) != nil,
        detail: detail(measure, newest.period),
        values: line(weeks, name),
        state: on_target(measure)
      }
    end
  end

  # The numbers of `name` over `weeks`: one for each week with a value.
  defp line(weeks, name),
    do:
      for(week <- weeks, m <- week.measures, m.name == name, n = number(m.value), n != nil, do: n)

  defp goal(_name, %{goal: goal}), do: goal
  defp goal(name, nil) when name in ~w(lead_time deploy_frequency tokens_per_card), do: "Speed"
  defp goal(_name, nil), do: "Reliability"

  defp detail(nil, nil), do: "no week counted yet"
  defp detail(nil, period), do: "not counted in #{period}"
  defp detail(%{target: nil}, period), do: period
  defp detail(%{target: target}, period), do: "target #{target} · #{period}"

  defp on_target(%{target: target, value: value}) when is_integer(target) do
    case number(value) do
      nil -> :idle
      n when n <= target -> :success
      _n -> :warning
    end
  end

  defp on_target(_measure), do: :idle

  # The number of a value on the line: the median of a time, the value of a number, nil for no data.
  defp number(%{"median" => median}), do: median
  defp number(value) when is_number(value), do: value
  defp number(_value), do: nil

  defp value(name, value) when name in ~w(lead_time time_to_restore) do
    case number(value) do
      nil -> nil
      seconds -> span(seconds)
    end
  end

  defp value("deploy_frequency", n) when is_number(n), do: "#{decimal(n)} / day"
  defp value("change_failure_rate", n) when is_number(n), do: "#{decimal(n * 100)}%"
  defp value(_name, n) when is_number(n), do: decimal(n)
  defp value(_name, _value), do: nil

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
