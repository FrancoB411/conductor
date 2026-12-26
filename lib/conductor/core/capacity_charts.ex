defmodule Conductor.Core.CapacityCharts do
  @moduledoc """
  Calculates the six charts of the section Capacity of the Progress page (conductor#732): the CI places in use and the
  wait for one, and the used CPU, memory and disk of the machines. The functions are pure. The CapacityHours Sensor
  reads the samples, and `Conductor.Core.CiCatalog.hours/2` gives the values of CI.

  Each chart holds one value for each of the last 24 hours. An hour is the 60 minutes that end at the time of the read,
  or 1 to 23 hours before it. So the newest value always covers a whole hour.

  - A value is the average of its hour. The disk has the newest value of its hour.
  - The workstation is the machine that runs Conductor and CI. The server is each other machine that sends its metrics.
    With more than one, or with more than one disk, the chart shows the fullest.
  - An hour with no sample has no value.

  A chart names only the kind of its budget. `Conductor.Core.Capacity` gives the budget, the level of the warning and the
  state of each value. So the page, the to-do lists and the messages judge a value by one list of budgets.
  """

  alias Conductor.Core.Capacity
  alias Conductor.Core.OwnerTime

  # How many CI jobs run at the same time: the capacity of the CI runner.
  @ci_places Application.compile_env!(:conductor, [__MODULE__, :ci_places])

  @hour 3600
  @hours 24

  @typedoc "One series of the store: its labels, and its samples, each `{Unix seconds, value}`, the oldest first."
  @type series :: %{
          labels: %{String.t() => String.t()},
          samples: [{at :: integer(), value :: number()}]
        }

  @typedoc """
  What the charts need: the time of the read, the hours of CI (`Conductor.Core.CiCatalog.hours/2`; nil before the first
  read of CI, and none when the last read is too old), and the series of each kind. A query that failed has no series.
  """
  @type read :: %{
          now: DateTime.t(),
          ci: [%{in_use: float() | nil, wait: float() | nil}] | nil,
          series: %{optional(:cpu | :memory | :disk) => [series()]}
        }

  @typedoc """
  One chart: the value and the state of each hour, the oldest first, nil for an hour with no value. `budget` is nil for
  a chart with no goal, and `warn_from` is the value from which it warns. `places` is the count of the CI places. With
  `loading?`, no Sensor read the chart since the start of Conductor.
  """
  @type chart :: %{
          name: String.t(),
          values: [number() | nil],
          states: [Capacity.state() | nil],
          budget: number() | nil,
          warn_from: number() | nil,
          places: pos_integer(),
          loading?: boolean()
        }

  @doc """
  The hour on the Owner's clock at which each value ends, and the six charts, in the order of the page. `workstation` is
  the host name of the machine that runs Conductor.
  """
  @spec of(read(), String.t()) :: %{hours: [0..23], charts: [chart()]}
  def of(%{now: now} = read, workstation),
    do: %{
      hours: for(back <- back(), do: OwnerTime.hour(DateTime.add(now, -back * @hour))),
      charts: ci_charts(read.ci) ++ machine_charts(read, workstation)
    }

  defp ci_charts(hours),
    do: [ci("ci_places", nil, hours, :in_use), ci("ci_wait", :ci_queue, hours, :wait)]

  defp machine_charts(read, workstation) do
    own = &(&1.labels["host"] == workstation)
    other = &(not own.(&1))

    [
      machine("cpu_busy", :cpu, read, own, &mean/1),
      machine("memory_workstation", :memory, read, own, &mean/1),
      machine("memory_server", :memory, read, other, &mean/1),
      machine("disk_server", :disk, read, other, &List.last/1)
    ]
  end

  @doc "How many hours before the read each value ends, the oldest first."
  @spec back() :: Range.t()
  def back, do: (@hours - 1)..0//-1

  defp ci(name, kind, nil, _key), do: %{chart(name, kind, no_values()) | loading?: true}
  defp ci(name, kind, [], _key), do: chart(name, kind, no_values())
  defp ci(name, kind, hours, key), do: chart(name, kind, Enum.map(hours, & &1[key]))

  defp machine(name, kind, read, machine?, value) do
    now = DateTime.to_unix(read.now)

    by_series =
      for series <- Map.get(read.series, kind, []),
          machine?.(series),
          do: hourly(series, now, value)

    values =
      for back <- back(),
          do: by_series |> Enum.flat_map(&List.wrap(&1[back])) |> Enum.max(fn -> nil end)

    chart(name, kind, values)
  end

  # The value of each hour of a series, by how many hours before `now` the hour ends.
  defp hourly(%{samples: samples}, now, value) do
    samples
    |> Enum.group_by(fn {at, _value} -> div(now - at, @hour) end, &elem(&1, 1))
    |> Map.new(fn {back, values} -> {back, value.(values)} end)
  end

  defp mean(values), do: Enum.sum(values) / length(values)

  defp no_values, do: List.duplicate(nil, @hours)

  defp chart(name, kind, values),
    do: %{
      name: name,
      values: values,
      states: Enum.map(values, &state(kind, &1)),
      budget: kind && Capacity.budget(kind),
      warn_from: kind && Capacity.warns_at(kind),
      places: @ci_places,
      loading?: false
    }

  defp state(_kind, nil), do: nil
  defp state(nil, _value), do: :ok
  defp state(kind, value), do: Capacity.state(%{id: "", kind: kind, samples: [{0, value}]}, nil)
end
