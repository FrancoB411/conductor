defmodule Conductor.Core.Capacity.Crossings do
  @moduledoc """
  What each read of the capacity signals changes (conductor#669): the state and the line of each signal for the to-do
  lists, each signal that crossed its budget since the Owner last heard of it, and each signal with no data. The functions
  are pure.
  `Conductor.Core.Capacity` gives the state of one signal, and the StateKeeper keeps what `put/3` gives.
  """

  alias Conductor.Core.Capacity
  alias Conductor.Core.Events.CapacityChanged

  @typedoc """
  What the StateKeeper keeps of each signal, by its name: its state, its line for a to-do list, and the time in Unix
  seconds of the message to the Owner while the signal is `:over`: nil for none, `:unknown` while no read told it. A
  signal with no data has the state `:no_data`.
  """
  @type kept :: %{
          String.t() => %{
            state: Capacity.state() | :no_data,
            words: String.t(),
            told: integer() | nil | :unknown
          }
        }

  @typedoc "One read of the Sensor (`Conductor.Core.Facts.CapacityRead`)."
  @type read :: %{
          required(:signals) => [Capacity.signal()],
          required(:missing) => [String.t()],
          optional(atom()) => term()
        }

  @doc """
  The names of the signals of `signals` that may still be past their budget from before a restart, as `kept` does not
  know them: the StateKeeper reads the time of the newest message to the Owner about each from its Action log, and gives
  it to `put/3`. So a restart sends no second message.
  """
  @spec untold(kept(), [Capacity.signal()]) :: [String.t()]
  def untold(kept, signals) do
    for %{id: id, kind: kind} = signal <- signals,
        {_at, value} = Capacity.newest(signal),
        not Capacity.fell_back?(kind, value),
        not match?(%{^id => %{told: told}} when told != :unknown, kept),
        do: id
  end

  @doc """
  What to keep of `read`, the newest read, after `kept`, and the Event of the read, none when nothing changed. `told`
  holds the time of the newest message about each signal of `untold/2`: nil for never, `:unknown` for a read that failed.

  A signal past its budget gives a message when the Owner got none since the signal last fell back under 90% of its
  budget. A signal that fell back and crossed again between two reads counts too. While the time is unknown, no message
  goes out, and the next read asks for it again.

  Each name of `missing`, a signal that its machine should have and that the store does not hold, is kept under a name
  of its own. So the TechLead hears of the lost data, and later of the signal itself.
  """
  @spec put(kept(), read(), %{String.t() => integer() | nil | :unknown}) ::
          {kept(), [CapacityChanged.t()]}
  def put(kept, %{signals: signals, missing: missing}, told) do
    judged = Enum.map(signals, &judge(&1, kept, told))
    entries = for {id, entry, _crossed} <- judged, do: {id, entry}
    new = Map.new(entries ++ Enum.map(missing, &no_data/1))
    crossed = for {_id, _entry, crossed} <- judged, crossing <- crossed, do: crossing

    {new, changed(shown(kept), shown(new), crossed)}
  end

  defp changed(shown, shown, []), do: []
  defp changed(_before, _shown, crossed), do: [%CapacityChanged{crossed: crossed}]

  defp no_data(id),
    do:
      {id <> " data",
       %{
         state: :no_data,
         words:
           "#{id} has no data: the metrics store cannot tell it, so Conductor cannot warn of it",
         told: nil
       }}

  # The signals that a to-do list holds, each with its state.
  defp shown(kept),
    do: for({id, %{state: state}} <- kept, state != :ok, into: %{}, do: {id, state})

  # What to keep of `signal`, after `kept` and `told`, and its crossing: none or one.
  defp judge(%{id: id} = signal, kept, told) do
    before = kept[id]
    told = still_told(signal, told(before, told[id]))
    state = Capacity.state(signal, state_before(told, before))
    words = words(signal)
    {at, _value} = Capacity.newest(signal)

    if state == :over and told == nil,
      do:
        {id, %{state: state, words: words, told: at},
         [%{signal: id, text: message(words), at: at}]},
      else: {id, %{state: state, words: words, told: told}, []}
  end

  # The time of the newest message: what was kept, else what the Action log told.
  defp told(%{told: kept}, _told) when kept != :unknown, do: kept
  defp told(_before, told), do: told

  # A message counts until a sample after it fell back.
  defp still_told(%{kind: kind, samples: samples}, told) when is_integer(told) do
    if Enum.any?(samples, fn {at, value} -> at > told and Capacity.fell_back?(kind, value) end),
      do: nil,
      else: told
  end

  defp still_told(_signal, told), do: told

  # A signal whose message still counts is `:over`, also after a restart. One that fell back between two reads is not.
  defp state_before(told, _before) when is_integer(told), do: :over
  defp state_before(_told, %{state: :over}), do: :warn
  defp state_before(_told, before), do: before[:state]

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
