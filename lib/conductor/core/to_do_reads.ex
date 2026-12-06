defmodule Conductor.Core.ToDoReads do
  @moduledoc """
  What Conductor knows of the TechLead's to-do list in the TechLead's session (conductor#275): the list it handed on
  to be typed, the list it typed, the items that the TechLead read, and the items that the TechLead did not see in
  time. The functions are pure: the StateKeeper keeps the value in memory, and calls them at each Clock Fact, at each
  `Engineers` Fact, and at each run of the Command `tell_tech_lead`.

  1. **A changed list waits for the end of a turn** (`clock/4`). At a Clock Fact, the list goes on to be typed (one
     `ToDoChanged` Event) when it holds an item, its fingerprint (`Conductor.Core.ToDo.fingerprint/1`) differs from the
     last list handed on, the TechLead's state line shows the `Stop` of a turn, and no typed list waits for its read.
     So a list that changes again during a turn is typed once, as its newest form.
  2. **Typed** (`typed/3`): the run of `tell_tech_lead` that ended `done` for the list handed on. A run that failed,
     or a job that ObanUniqueJob dropped, types nothing. From then on, each new item of the list waits for a read.
  3. **Read** (`line/2`): the TechLead's state line shows the `UserPromptSubmit` of the typed list's fingerprint, then
     the `Stop` of that turn. The Engineers Sensor reads the line every Poller pass, so a turn shorter than a pass
     shows only its `Stop`: a `Stop` after the list was typed counts too, since Conductor typed it between turns. Each
     item of a read list counts as seen. The TechLead writes no marker.
  4. **Not seen** (`clock/4`, `owner_items/3`): an item that no read list holds `ack_within` seconds after Conductor
     first typed it goes on the Owner's list as `not-acknowledged`, and alerts the Owner once.

  An item is done when its Stop ends (`Conductor.Core.Stops`): an item that leaves the list leaves each record here
  too, so the value holds no more keys than the TechLead's list.

  **Bound:** in memory only, a few keys for each item of the TechLead's list. A restart forgets it: the list is handed
  on again, and ObanUniqueJob drops a list that it typed already, so no item waits for a read after a restart.
  """

  alias Conductor.Core.Events.ToDoChanged
  alias Conductor.Core.ToDo

  @typedoc """
  The list handed on, by its fingerprint and the keys of its items; the list typed, with the time; the time each item
  first typed waits for a read since, by key; the keys read; the keys that alerted the Owner; the fingerprint of the
  prompt of the TechLead's turn; and the items of the last Clock Fact.
  """
  @type t :: %{
          handed: %{fingerprint: String.t(), keys: [String.t()]} | nil,
          typed: %{fingerprint: String.t(), keys: [String.t()], at: DateTime.t()} | nil,
          waiting: %{String.t() => DateTime.t()},
          seen: MapSet.t(String.t()),
          alerted: MapSet.t(String.t()),
          turn: String.t() | nil,
          items: [map()]
        }

  @typedoc "The TechLead's state line, as the Engineers Sensor reads it: its hook, its time and the list its prompt names."
  @type line :: %{hook: String.t() | nil, at: DateTime.t() | nil, list: String.t() | nil} | nil

  @typedoc "A list that the TechLead read: its fingerprint and the time of the Stop of its turn."
  @type read :: %{fingerprint: String.t(), at: DateTime.t()}

  @doc "What Conductor knows before its first Fact: nothing typed, nothing read."
  @spec new() :: t()
  def new,
    do: %{
      handed: nil,
      typed: nil,
      waiting: %{},
      seen: MapSet.new(),
      alerted: MapSet.new(),
      turn: nil,
      items: []
    }

  @doc """
  At a Clock Fact at `now`, with `items` the TechLead's list and `line` its state line: the new value, the
  `ToDoChanged` Event of a list to type (none or one), and each item that no read list held `ack_within` seconds after
  it was first typed, once.
  """
  @spec clock(t(), [map()], line(), {DateTime.t(), non_neg_integer()}) ::
          {t(), [ToDoChanged.t()], [{map(), DateTime.t()}]}
  def clock(reads, items, line, {now, ack_within}) do
    keys = Enum.map(items, &ToDo.key/1)
    reads = keep(reads, items, keys)

    late =
      for {item, at} <- unread(reads, now, ack_within), not alerted?(reads, item), do: {item, at}

    alerted =
      Enum.reduce(late, reads.alerted, fn {item, _at}, set -> MapSet.put(set, ToDo.key(item)) end)

    {reads, changed} = hand(%{reads | alerted: alerted}, items, keys, {line, now})
    {reads, changed, late}
  end

  # The records of the items of `items` only: an item whose Stop ended is done.
  defp keep(reads, items, keys) do
    set = MapSet.new(keys)

    %{
      reads
      | waiting: Map.take(reads.waiting, keys),
        seen: MapSet.intersection(reads.seen, set),
        alerted: MapSet.intersection(reads.alerted, set),
        items: items
    }
  end

  defp alerted?(reads, item), do: MapSet.member?(reads.alerted, ToDo.key(item))

  # The list goes on to be typed when it holds an item, it is new, the TechLead is between turns, and no typed list
  # waits for its read.
  defp hand(reads, items, keys, {line, now}) do
    fingerprint = ToDo.fingerprint(items)

    if items != [] and fingerprint != handed(reads) and reads.typed == nil and stop?(line) do
      event = %ToDoChanged{
        fingerprint: fingerprint,
        count: length(items),
        text: ToDo.text(items, reads.seen),
        at: Calendar.strftime(now, "%Y-%m-%d %H:%M UTC")
      }

      {%{reads | handed: %{fingerprint: fingerprint, keys: keys}}, [event]}
    else
      {reads, []}
    end
  end

  defp handed(%{handed: %{fingerprint: fingerprint}}), do: fingerprint
  defp handed(_reads), do: nil

  defp stop?(%{hook: "Stop"}), do: true
  defp stop?(_line), do: false

  @doc """
  The value after the run of `tell_tech_lead` that typed the list `fingerprint` at `now`: when it is the list handed on,
  it is typed, and each of its items that the TechLead has not read waits for a read from `now`, or from the time it
  was first typed.
  """
  @spec typed(t(), String.t(), DateTime.t()) :: t()
  def typed(%{handed: %{fingerprint: fingerprint, keys: keys}} = reads, fingerprint, now) do
    new = for key <- keys, not MapSet.member?(reads.seen, key), into: %{}, do: {key, now}

    %{
      reads
      | typed: %{fingerprint: fingerprint, keys: keys, at: now},
        waiting: Map.merge(new, reads.waiting),
        turn: nil
    }
  end

  def typed(reads, _fingerprint, _now), do: reads

  @doc """
  The value after the TechLead's state line `line`, and the list it read, when the line shows the end of the turn of
  the typed list: none or one.
  """
  @spec line(t(), line()) :: {t(), [read()]}
  def line(%{typed: %{fingerprint: fingerprint}} = reads, %{
        hook: "UserPromptSubmit",
        list: fingerprint
      }),
      do: {%{reads | turn: fingerprint}, []}

  def line(%{typed: %{} = typed} = reads, %{hook: "Stop", at: %DateTime{} = at}) do
    if reads.turn == typed.fingerprint or DateTime.compare(at, typed.at) == :gt do
      seen = MapSet.union(reads.seen, MapSet.new(typed.keys))

      {%{reads | typed: nil, turn: nil, seen: seen, waiting: Map.drop(reads.waiting, typed.keys)},
       [%{fingerprint: typed.fingerprint, at: at}]}
    else
      {reads, []}
    end
  end

  def line(reads, _line), do: {reads, []}

  @doc """
  The items of the Owner's list at `now`: one `not-acknowledged` item for each item of the TechLead's list that no
  read list held `ack_within` seconds after Conductor first typed it (`Conductor.Core.ToDo.not_acknowledged/2`).
  """
  @spec owner_items(t(), DateTime.t(), non_neg_integer()) :: [map()]
  def owner_items(reads, now, ack_within),
    do: for({item, at} <- unread(reads, now, ack_within), do: ToDo.not_acknowledged(item, at))

  # Each item of the last list with the time it was first typed, when that is `ack_within` seconds or more before
  # `now`.
  defp unread(reads, now, ack_within) do
    for item <- reads.items,
        at = reads.waiting[ToDo.key(item)],
        at != nil,
        DateTime.diff(now, at) >= ack_within,
        do: {item, at}
  end
end
