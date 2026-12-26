defmodule Conductor.Core.Capacity do
  @moduledoc """
  Compares each capacity signal of the machines and of CI with its budget (conductor#669): the used memory, swap and disk and the
  load of each machine, and the memory of each container. The functions are pure. The Capacity Sensor reads the signals,
  and `Capacity.Crossings` tells what each read changes.

  The budgets are one list in the config (`config :conductor, Conductor.Core.Capacity, budgets:`), one for each kind of
  signal. `state/2` gives the state of a signal:

  - `:over`: the value is past the budget. The Owner's to-do list holds it, and the Owner gets one message for each time
    that the signal crosses its budget. The state ends only under 90% of the budget, so a signal that moves around its
    budget sends one message, not one at each crossing.
  - `:warn`: the value is at 80% of the budget or more, or the 24-hour linear trend crosses the budget within the next 24
    hours. The TechLead's to-do list holds it. A warning ends only under 75% of the budget and with no such trend, so a
    signal that moves around 80% does not add and drop its item at each read.
  - `:ok`: anything else. No list holds it.

  Each kind has its own warning level, `levels` of the same config: `warn` and `until` are the shares of the budget at
  which a warning starts and under which it ends. A kind with no level there has the `default` one, the 80% and the 75%
  above. A value under `least` is `:ok`, whatever its budget (conductor#670).

  The budget `cpu` is that of a chart only (conductor#732, `Conductor.Core.CapacityCharts`): no signal has it, so a busy
  CPU gives no item and no message.

  The signals of CI (conductor#670, `Conductor.Core.CiCatalog`) are in minutes. A signal of a CI job carries its own
  budget as `limit`.

  The trend is the least-squares line through the samples of the last 24 hours, drawn on from the newest value. Samples
  of less than 12 hours have no trend: the first minutes of a new container would else say that its memory soon ends.
  """

  # The budget of each kind of signal.
  @budgets Application.compile_env!(:conductor, [__MODULE__, :budgets])

  # The share of the budget under which a signal that was past it is no longer `:over`.
  @over_until 0.9

  # The warning level of each kind of signal, and the default one.
  @levels Application.compile_env!(:conductor, [__MODULE__, :levels])

  # A trend that crosses the budget later than this many seconds from now is no warning, and one from samples of less
  # than this many seconds is no trend.
  @ahead 24 * 3600
  @trend_from 12 * 3600

  @typedoc "The kind of a signal: the key of its budget, or a CI job with a fixed or a learned budget of its own."
  @type kind ::
          :memory
          | :swap
          | :disk
          | :load
          | :cpu
          | :container
          | :ci_queue
          | :ci_idle
          | :ci_job
          | :ci_learned

  @typedoc """
  One signal, as the Capacity Sensor reads it (`Conductor.Core.Facts.CapacityRead`), or as `Conductor.Core.CiCatalog`
  calculates it. `limit` is the budget of a signal that has its own.
  """
  @type signal :: %{
          required(:id) => String.t(),
          required(:kind) => kind(),
          required(:samples) => [{at :: integer(), value :: float()}, ...],
          optional(:limit) => number()
        }

  @type state :: :ok | :warn | :over

  @doc """
  The budget of a signal, or of the signals of a kind.

      iex> Conductor.Core.Capacity.budget(:swap)
      50
      iex> Conductor.Core.Capacity.budget(%{id: "CI job laws", kind: :ci_job, limit: 5, samples: [{1, 2.0}]})
      5
  """
  @spec budget(kind() | signal()) :: number()
  def budget(%{limit: limit}), do: limit
  def budget(%{kind: kind}), do: budget(kind)
  def budget(kind), do: Map.fetch!(@budgets, kind)

  @doc """
  The value from which the signals of `kind` warn: its share of their budget.

      iex> Conductor.Core.Capacity.warns_at(:swap)
      40.0
  """
  @spec warns_at(kind()) :: float()
  def warns_at(kind), do: budget(kind) * level(kind).warn

  # The warning level of `kind`.
  defp level(kind), do: Map.get(@levels, kind, @levels.default)

  @doc """
  The state of `signal`, whose state at the read before was `before`, nil for none.

      iex> memory = &%{id: "server memory", kind: :memory, samples: [{1_798_227_000, &1}]}
      iex> for used <- [60.0, 70.0, 86.0], do: Conductor.Core.Capacity.state(memory.(used), nil)
      [:ok, :warn, :over]
      iex> {Conductor.Core.Capacity.state(memory.(65.0), :warn), Conductor.Core.Capacity.state(memory.(80.0), :over)}
      {:warn, :over}
  """
  @spec state(signal(), state() | nil) :: state()
  def state(%{kind: kind} = signal, before) do
    {_at, value} = newest(signal)

    cond do
      least?(kind, value) ->
        :ok

      over?(signal, value, before) ->
        :over

      value >= budget(signal) * warn_from(level(kind), before) or crosses_in(signal) != nil ->
        :warn

      true ->
        :ok
    end
  end

  # Under the least value that the level of `kind` judges.
  defp least?(kind, value), do: value < Map.get(level(kind), :least, 0)

  # Past the budget, or since then never under 90% of it.
  defp over?(signal, value, :over), do: not fell_back?(signal, value)
  defp over?(signal, value, _before), do: value > budget(signal)

  # A signal that had a warning or was past its budget keeps a warning down to a lower share of the budget.
  defp warn_from(level, before) when before in [:warn, :over], do: level.until
  defp warn_from(level, _before), do: level.warn

  @doc """
  True when `value` of `signal`, a signal or its kind, ends its `:over` state: it is under 90% of the budget, or under
  the least value that its level judges.

      iex> for used <- [76.0, 77.0], do: Conductor.Core.Capacity.fell_back?(:memory, used)
      [true, false]
  """
  @spec fell_back?(kind() | signal(), number()) :: boolean()
  def fell_back?(%{kind: kind} = signal, value),
    do: least?(kind, value) or value < budget(signal) * @over_until

  def fell_back?(kind, value), do: value < budget(kind) * @over_until

  @doc """
  The seconds until the trend of `signal` crosses its budget: nil when it is past the budget already, or when its trend
  does not cross it within 24 hours.
  """
  @spec crosses_in(signal()) :: non_neg_integer() | nil
  def crosses_in(%{samples: samples} = signal) do
    {_at, value} = newest(signal)
    left = budget(signal) - value
    slope = slope(samples)

    if left >= 0 and slope > 0 and left <= slope * @ahead, do: trunc(left / slope)
  end

  # The change of the value in one second, by the least-squares line through `samples`; 0 for samples of less than 12
  # hours.
  defp slope([{first, _value} | _rest] = samples) do
    {last, _value} = List.last(samples)
    if last - first < @trend_from, do: 0.0, else: least_squares(samples)
  end

  defp least_squares(samples) do
    count = length(samples)
    mean_at = Enum.sum_by(samples, &elem(&1, 0)) / count
    mean_value = Enum.sum_by(samples, &elem(&1, 1)) / count

    Enum.sum_by(samples, fn {at, value} -> (at - mean_at) * (value - mean_value) end) /
      Enum.sum_by(samples, fn {at, _value} -> (at - mean_at) ** 2 end)
  end

  @doc "The newest sample of `signal`."
  @spec newest(signal()) :: {integer(), float()}
  def newest(%{samples: samples}), do: List.last(samples)
end
