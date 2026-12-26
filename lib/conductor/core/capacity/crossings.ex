defmodule Conductor.Core.Capacity.Crossings do
  @moduledoc """
  What each read of the capacity signals changes (conductor#669): the state and the line of each signal for the
  TechLead's to-do list, and each signal with no data. The functions are pure. `Conductor.Core.Capacity` gives the state
  of one signal, and the StateKeeper keeps what `put/2` gives, in memory only: one entry for each signal of the newest
  read.
  """

  alias Conductor.Core.Capacity
  alias Conductor.Core.Events.CapacityChanged

  # The kinds of CI whose values are minutes (conductor#670).
  @in_minutes [:ci_queue, :ci_job, :ci_learned]

  @typedoc """
  What the StateKeeper keeps of each signal, by its name: its state and its line for the to-do list. A signal with no
  data has the state `:no_data`.
  """
  @type kept :: %{
          String.t() => %{state: Capacity.state() | :no_data, words: String.t()}
        }

  @typedoc "One read of the Sensor (`Conductor.Core.Facts.CapacityRead`)."
  @type read :: %{
          required(:signals) => [Capacity.signal()],
          required(:missing) => [String.t()],
          optional(atom()) => term()
        }

  @doc """
  What to keep of `read`, the newest read, after `kept`, and the Event of the read, none when no list changed.

  Each name of `missing`, a signal that its machine should have and that the store does not hold, is kept under a name
  of its own. So the TechLead hears of the lost data, and later of the signal itself.
  """
  @spec put(kept(), read()) :: {kept(), [CapacityChanged.t()]}
  def put(kept, %{signals: signals, missing: missing}) do
    new = Map.new(Enum.map(signals, &judge(&1, kept)) ++ Enum.map(missing, &no_data/1))
    {new, changed(shown(kept), shown(new))}
  end

  defp judge(%{id: id} = signal, kept),
    do: {id, %{state: Capacity.state(signal, kept[id][:state]), words: words(signal)}}

  defp no_data(id),
    do:
      {id <> " data",
       %{
         state: :no_data,
         words:
           "#{id} has no data: the metrics store cannot tell it, so Conductor cannot warn of it"
       }}

  defp changed(shown, shown), do: []
  defp changed(_before, shown), do: [%CapacityChanged{shown: shown}]

  # The signals that a to-do list holds, each with its state.
  defp shown(kept),
    do: for({id, %{state: state}} <- kept, state != :ok, into: %{}, do: {id, state})

  # The line of a signal, such as "server disk / at 66% of 85% (78% of budget), reaches 85% in about 18 hours".
  defp words(%{kind: :ci_idle} = signal) do
    {_at, value} = Capacity.newest(signal)
    "a CI job waits #{trunc(value)} minutes and the runner runs nothing"
  end

  defp words(%{id: id, kind: kind} = signal) do
    {_at, value} = Capacity.newest(signal)
    budget = Capacity.budget(signal)

    "#{id} at #{amount(kind, value)} of #{amount(kind, budget)}#{unit(kind)} " <>
      "(#{round(value / budget * 100)}% of budget)" <>
      trend(kind, budget, Capacity.crosses_in(signal))
  end

  defp amount(:load, value), do: "#{Float.round(value / 1, 2)}"
  defp amount(kind, value) when kind in @in_minutes, do: duration(round(value * 60))
  defp amount(_percent, value), do: "#{round(value)}%"

  defp duration(seconds) when seconds < 60, do: "#{seconds} s"
  defp duration(seconds) when rem(seconds, 60) == 0, do: "#{div(seconds, 60)} min"
  defp duration(seconds), do: "#{div(seconds, 60)} min #{rem(seconds, 60)} s"

  defp unit(:load), do: " per CPU thread"
  defp unit(_percent), do: ""

  defp trend(_kind, _budget, nil), do: ""

  defp trend(kind, budget, seconds),
    do: ", reaches #{amount(kind, budget)} in about #{hours(max(round(seconds / 3600), 1))}"

  defp hours(1), do: "1 hour"
  defp hours(hours), do: "#{hours} hours"
end
