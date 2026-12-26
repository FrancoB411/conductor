defmodule Conductor.Core.Capacity.Crossings do
  @moduledoc """
  What each read of the capacity signals changes (conductor#669): the state and the line of each signal for the to-do
  lists, each signal that crossed its budget since the Owner last heard of it, and each signal with no data. The functions
  are pure.
  `Conductor.Core.Capacity` gives the state of one signal, and the StateKeeper keeps what `put/3` gives.
  """

  alias Conductor.Core.Capacity
  alias Conductor.Core.Events.CapacityChanged

  # The kinds of CI whose values are minutes (conductor#670).
  @in_minutes [:ci_queue, :ci_job, :ci_learned]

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
  The names of the signals of `signals` whose message to the Owner `kept` does not know, as after a restart: the
  StateKeeper reads the time of the message that still counts for each from its Action log, and gives it to `ended/3` and
  `put/3`. So a restart sends no second message. A signal under its budget counts too: it may have fallen back while
  Conductor was down, and `ended/3` must tell that while the samples still show it.
  """
  @spec untold(kept(), [Capacity.signal()]) :: [String.t()]
  def untold(kept, signals) do
    for %{id: id} <- signals,
        not match?(%{^id => %{told: told}} when told != :unknown, kept),
        do: id
  end

  @doc """
  Each signal of `signals` whose message to the Owner counts no more, with the time of the first sample after the message
  that fell back under 90% of the budget. `kept` and `told` are those of `put/3`.

  The samples hold 24 hours only. So the StateKeeper writes each fall back into its Action log, and the old message does
  not count again after a later restart.
  """
  @spec ended(kept(), [Capacity.signal()], %{String.t() => integer() | nil | :unknown}) ::
          [{String.t(), integer()}]
  def ended(kept, signals, told) do
    for %{id: id} = signal <- signals,
        at = fell_back_at(signal, told(kept[id], told[id])),
        do: {id, at}
  end

  @doc """
  What to keep of `read`, the newest read, after `kept`, and the Event of the read, none when nothing changed. `told`
  holds the time of the message that still counts for each signal of `untold/2`: nil for none, `:unknown` for a read that failed.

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
  defp still_told(signal, told), do: if(fell_back_at(signal, told), do: nil, else: told)

  # The time of the first sample after the message at `told` that fell back: nil for none, or for no message.
  defp fell_back_at(%{samples: samples} = signal, told) when is_integer(told) do
    Enum.find_value(samples, fn {at, value} ->
      if at > told and Capacity.fell_back?(signal, value), do: at
    end)
  end

  defp fell_back_at(_signal, _told), do: nil

  # A signal whose message still counts is `:over`, also after a restart. One that fell back between two reads is not.
  defp state_before(told, _before) when is_integer(told), do: :over
  defp state_before(_told, %{state: :over}), do: :warn
  defp state_before(_told, before), do: before[:state]

  defp message(words),
    do:
      "Conductor read #{words}. The signal is past its budget. Ask the TechLead for a solution. " <>
        "The Progress page shows the signal until it falls back."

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
