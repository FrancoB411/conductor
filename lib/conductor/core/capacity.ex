defmodule Conductor.Core.Capacity do
  @moduledoc """
  Compares each capacity signal of the machines with its budget (conductor#669): the used memory, swap and disk and the
  load of each machine, and the memory of each container. The functions are pure. The Capacity Sensor reads the signals,
  and `Capacity.Crossings` tells what each read changes.

  The budgets are one list in the config (`config :conductor, Conductor.Core.Capacity, budgets:`), one for each kind of
  signal. `state/2` gives the state of a signal:

  - `:over`: the value is past the budget. The Owner's to-do list holds it, and the Owner gets one message for each time
    that the signal crosses its budget.
  - `:warn`: the value is at 80% of the budget or more, or the 24-hour linear trend crosses the budget within the next 24
    hours. The TechLead's to-do list holds it. A warning ends only under 75% of the budget and with no such trend, so a
    signal that moves around 80% does not add and drop its item at each read.
  - `:ok`: anything else. No list holds it.

  The trend is the least-squares line through the samples of the last 24 hours, drawn on from the newest value. Samples
  of less than 12 hours have no trend: the first minutes of a new container would else say that its memory soon ends.
  """

  # The budget of each kind of signal.
  @budgets Application.compile_env!(:conductor, [__MODULE__, :budgets])

  # The shares of the budget at which a warning starts and under which it ends.
  @warn_from 0.8
  @warn_until 0.75

  # A trend that crosses the budget later than this many seconds from now is no warning, and one from samples of less
  # than this many seconds is no trend.
  @ahead 24 * 3600
  @trend_from 12 * 3600

  @typedoc "The kind of a signal: the key of its budget."
  @type kind :: :memory | :swap | :disk | :load | :container

  @typedoc "One signal as the Sensor reads it (`Conductor.Core.Facts.CapacityRead`)."
  @type signal :: %{
          id: String.t(),
          kind: kind(),
          samples: [{at :: integer(), value :: float()}, ...]
        }

  @type state :: :ok | :warn | :over

  @doc """
  The budget of the signals of `kind`.

      iex> Conductor.Core.Capacity.budget(:swap)
      50
  """
  @spec budget(kind()) :: number()
  def budget(kind), do: Map.fetch!(@budgets, kind)

  @doc """
  The state of `signal`, whose state at the read before was `before`, nil for none.

      iex> memory = &%{id: "server memory", kind: :memory, samples: [{1_798_227_000, &1}]}
      iex> for used <- [60.0, 70.0, 86.0], do: Conductor.Core.Capacity.state(memory.(used), nil)
      [:ok, :warn, :over]
      iex> Conductor.Core.Capacity.state(memory.(65.0), :warn)
      :warn
  """
  @spec state(signal(), state() | nil) :: state()
  def state(%{kind: kind} = signal, before) do
    {_at, value} = newest(signal)
    budget = budget(kind)
    # A signal that had a warning or was past its budget keeps a warning down to a lower share.
    warn_at = if before in [:warn, :over], do: @warn_until, else: @warn_from

    cond do
      value > budget -> :over
      value >= budget * warn_at -> :warn
      crosses_in(signal) != nil -> :warn
      true -> :ok
    end
  end

  @doc """
  The seconds until the trend of `signal` crosses its budget: nil when it is past the budget already, or when its trend
  does not cross it within 24 hours.
  """
  @spec crosses_in(signal()) :: non_neg_integer() | nil
  def crosses_in(%{kind: kind, samples: samples} = signal) do
    {_at, value} = newest(signal)
    left = budget(kind) - value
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
