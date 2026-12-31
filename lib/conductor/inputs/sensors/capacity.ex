defmodule Conductor.Inputs.Sensors.Capacity do
  @moduledoc """
  Reads each capacity signal of the machines (conductor#669): the used memory, swap and disk and the busy
  processors of each machine, and the memory of each container. It reads them from the store of the machine metrics
  through the MetricsStore Adapter, on its own Poller, and sends one `CapacityRead` Fact. It judges nothing:
  `Conductor.Core.Capacity` compares each signal with its budget.

  One read is one range query for each kind of signal (`Capacity.Queries`), which gives the last 24 hours of each
  signal of the kind.

  A signal whose newest sample is more than two samples older than the newest one of its machine is gone, such as a
  container that a deploy replaced, and the Fact leaves it out. A machine that sends nothing any more keeps its signals
  with their last values, until the store has no sample of the last 24 hours. So a warning does not end because the
  machine went down.

  Each machine has a memory, a disk and a processor signal. The Fact names each one that the store does not contain, so
  a signal with no data does not look healthy. A machine with no swap, or with no container, is no lost data.

  A query that fails, or a store with no signal at all, sends no Fact, and `read/0` gives the error.
  """

  alias Conductor.Adapters.MetricsStore
  alias Conductor.Core.Facts.CapacityRead
  alias Conductor.Inputs.Sensors.Capacity.Queries
  alias Conductor.Runtime.StateKeeper

  require Logger

  # The seconds that the newest sample of a signal may be older than the newest one of its machine: two samples.
  @gone_after 600

  # The kinds that each machine has.
  @each_machine [:memory, :disk, :cpu]

  @doc "Reads the signals once, and sends them to the StateKeeper as one Fact."
  @spec read() :: :ok | {:error, String.t()}
  def read do
    case signals() do
      {:ok, [_ | _] = signals} -> StateKeeper.update(fact(running(signals)))
      {:ok, []} -> failed("the metrics store holds no capacity signal of the last 24 hours")
      {:error, why} -> failed(why)
    end
  end

  defp failed(why) do
    Logger.error("The Capacity Sensor could not read: #{why}")
    {:error, why}
  end

  defp fact(signals) do
    kinds = MapSet.new(signals, &{&1.host, &1.kind})

    missing =
      for host <- signals |> Enum.map(& &1.host) |> Enum.uniq() |> Enum.sort(),
          kind <- @each_machine,
          not MapSet.member?(kinds, {host, kind}),
          do: "#{host} #{name(kind)}"

    %CapacityRead{signals: Enum.map(signals, &Map.delete(&1, :host)), missing: missing}
  end

  # The signals of each kind, or the error of the first query that fails.
  defp signals do
    Enum.reduce_while(Queries.all(), {:ok, []}, fn {kind, query}, {:ok, signals} ->
      case MetricsStore.last_day(query) do
        {:ok, series} -> {:cont, {:ok, signals ++ of_kind(kind, series)}}
        {:error, why} -> {:halt, {:error, why}}
      end
    end)
  end

  # One disk can have two mount points, such as a bind mount: it is one signal, by its shortest mount point.
  defp of_kind(:disk, series) do
    series
    |> Enum.sort_by(&{String.length(&1.labels["mountpoint"]), &1.labels["mountpoint"]})
    |> Enum.uniq_by(&{&1.labels["host"], &1.labels["device"]})
    |> Enum.map(&signal(:disk, &1))
  end

  defp of_kind(kind, series), do: Enum.map(series, &signal(kind, &1))

  defp signal(kind, %{labels: labels, samples: samples}),
    do: %{id: id(kind, labels), kind: kind, host: labels["host"], samples: samples}

  # The name of a signal, by which Conductor knows it at the next read.
  defp id(:disk, labels), do: "#{labels["host"]} disk #{labels["mountpoint"]}"
  defp id(:container, labels), do: "#{labels["host"]} container #{labels["name"]} memory"
  defp id(kind, labels), do: "#{labels["host"]} #{name(kind)}"

  defp name(:cpu), do: "processors"
  defp name(kind), do: "#{kind}"

  # The signals that still get samples while their machine sends any.
  defp running(signals) do
    newest =
      signals
      |> Enum.group_by(& &1.host, &newest/1)
      |> Map.new(fn {host, times} -> {host, Enum.max(times)} end)

    for signal <- signals,
        newest(signal) >= newest[signal.host] - @gone_after,
        do: signal
  end

  defp newest(%{samples: samples}), do: samples |> List.last() |> elem(0)
end
