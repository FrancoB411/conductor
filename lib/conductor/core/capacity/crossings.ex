defmodule Conductor.Core.Capacity.Crossings do
  @moduledoc """
  What each read of the capacity signals changes (conductor#669): the state and the line of each signal for the to-do
  lists, and each signal that crossed its budget since the Owner last heard of it. The functions are pure.
  `Conductor.Core.Capacity` gives the state of one signal, and the StateKeeper keeps what `put/3` gives.
  """

  alias Conductor.Core.Capacity
  alias Conductor.Core.Events.CapacityChanged

  @typedoc """
  What the StateKeeper keeps of each signal, by its name: its state, its line for a to-do list, and the time in Unix
  seconds of the last crossing that the Owner heard of: nil for none, `:unknown` while no read told it.
  """
  @type kept :: %{
          String.t() => %{
            state: Capacity.state(),
            words: String.t(),
            told: integer() | nil | :unknown
          }
        }

  @doc """
  The names of the signals of `signals` past their budget of which `kept` does not know when the Owner last heard: the
  StateKeeper reads that time from its Action log, and gives it to `put/3`. So a restart sends no second message.
  """
  @spec untold(kept(), [Capacity.signal()]) :: [String.t()]
  def untold(kept, signals) do
    for %{id: id} = signal <- signals,
        Capacity.state(signal, nil) == :over,
        not match?(%{^id => %{told: told}} when told != :unknown, kept),
        do: id
  end

  @doc """
  What to keep of `signals`, the newest read, after `kept`, and the Event of the read, none when nothing changed. `told`
  holds the time that the Owner last heard of each signal of `untold/2`: nil for never, `:unknown` for a read that
  failed.

  A signal past its budget crossed it when the Owner never heard of it, or when a sample since that time was within the
  budget. A signal that fell back and crossed again between two reads counts too. While the time is unknown, no message
  goes out, and the next read asks for it again.
  """
  @spec put(kept(), [Capacity.signal()], %{String.t() => integer() | nil | :unknown}) ::
          {kept(), [CapacityChanged.t()]}
  def put(kept, signals, told) do
    judged = for signal <- signals, do: judge(signal, kept[signal.id], told[signal.id])
    new = Map.new(judged, fn {id, entry, _crossed} -> {id, entry} end)
    crossed = Enum.flat_map(judged, fn {_id, _entry, crossed} -> crossed end)

    if crossed == [] and shown(kept) == shown(new),
      do: {new, []},
      else: {new, [%CapacityChanged{crossed: crossed}]}
  end

  # The signals that a to-do list holds, each with its state.
  defp shown(kept),
    do: for({id, %{state: state}} <- kept, state != :ok, into: %{}, do: {id, state})

  # What to keep of `signal`, after `before`, what was kept of it or nil, and its crossing: none or one.
  defp judge(%{id: id, samples: samples} = signal, before, told) do
    state = Capacity.state(signal, before[:state])
    told = if before[:told] in [nil, :unknown], do: told, else: before.told
    words = words(signal)
    {at, _value} = Capacity.newest(signal)

    if state == :over and crossed?(samples, told, Capacity.budget(signal.kind)),
      do:
        {id, %{state: state, words: words, told: at},
         [%{signal: id, text: message(words), at: at}]},
      else: {id, %{state: state, words: words, told: told}, []}
  end

  defp crossed?(_samples, :unknown, _budget), do: false
  defp crossed?(_samples, nil, _budget), do: true

  defp crossed?(samples, told, budget),
    do: Enum.any?(samples, fn {at, value} -> at > told and value <= budget end)

  defp message(words),
    do:
      "Conductor read #{words}. The signal is past its budget. Ask the TechLead for a solution. " <>
        "The Progress page shows the signal until it falls back."

  # The line of a signal, such as "server disk / at 66% of 85% (78% of budget), reaches 85% in about 18 hours".
  defp words(%{id: id, kind: kind} = signal) do
    {_at, value} = Capacity.newest(signal)
    budget = Capacity.budget(kind)

    "#{id} at #{amount(kind, value)} of #{amount(kind, budget)}#{unit(kind)} " <>
      "(#{round(value / budget * 100)}% of budget)" <>
      trend(kind, budget, Capacity.crosses_in(signal))
  end

  defp amount(:load, value), do: "#{Float.round(value / 1, 2)}"
  defp amount(_percent, value), do: "#{round(value)}%"

  defp unit(:load), do: " per CPU thread"
  defp unit(_percent), do: ""

  defp trend(_kind, _budget, nil), do: ""

  defp trend(kind, budget, seconds),
    do: ", reaches #{amount(kind, budget)} in about #{hours(max(round(seconds / 3600), 1))}"

  defp hours(1), do: "1 hour"
  defp hours(hours), do: "#{hours} hours"
end
