defmodule Conductor.Core.ToDoReads do
  @moduledoc """
  What Conductor knows of the TechLead's to-do list in the TechLead's session (conductor#275): the list it handed on
  to be typed, the list it typed, the items that the TechLead read, and the items that the TechLead did not see in
  time. The functions are pure: the StateKeeper keeps the value in memory, and calls them at each Clock Fact, at each
  `Engineers` Fact, and at each run of the Command `tell_tech_lead`.

  1. **A list with a new item that needs action waits for the end of a turn** (`clock/4`). At a Clock Fact, the whole
     list goes on to be typed (one `ToDoChanged` Event) when it holds an item that needs the TechLead to act
     (`Conductor.Core.Stops.needs_action?/1`, conductor#446) and that the TechLead did not read and no list handed on
     held, the TechLead's state line shows the `Stop` of a turn, and no typed list waits for its read. So a list that
     changes again during a turn is typed once, as its newest form. A quiet item, such as `ci-running` within "No CI
     started after", and an item that leaves the list type nothing: the TechLead reads them with `to_do` when it wants.
  2. **Typed** (`typed/3`): the run of `tell_tech_lead` that ended `done` for the list handed on.
  3. **Read** (`line/2`): the TechLead's state line shows the `UserPromptSubmit` of the fingerprint of the list handed
     on, then the `Stop` of that turn. The Engineers Sensor reads the line every Poller pass, so a turn shorter than a
     pass shows only its `Stop`: a `Stop` after the list was typed counts too, since Conductor typed it between turns.
     Each item of a read list that needs action counts as seen, by its key. A quiet item does not: it turns into one
     that needs action under the same key, and the TechLead must then hear of it. The TechLead writes no marker.
  4. **Not seen** (`clock/4`, `owner_items/3`): each item that needs action waits for a read from the Clock Fact at
     which it first joins the TechLead's list. A quiet item waits for no read: Conductor does not type it. A machine's item
     that passes its time budget needs action then, and the TechLead hears of it (`Conductor.Core.Stops.needs_action?/1`,
     conductor#650); an item that the Owner ends reaches the Owner as a Delay. An item that no read list holds `ack_within` seconds later goes on the Owner's list as
     `not-acknowledged`, and alerts the Owner. So the Owner hears of it also when Conductor never typed it: a
     TechLead session that is gone, a turn that never ends, or a job that ObanUniqueJob dropped. A capacity signal past
     its budget goes there too, so a full disk reaches the Owner when the TechLead is gone. A capacity warning never
     does (conductor#669).
  5. **One alert for all the items not seen, and at most one in 6 hours** (`clock/4`, conductor#782): the Owner has one act
     for all of them, a look at the TechLead's session. An alert names each unread item. An item that turns late within
     the 6 hours waits for their end, and alerts then when it is still unread.

  An item is done when its Stop ends (`Conductor.Core.Stops`): an item that leaves the list leaves each record here
  too, so the value holds no more keys than the TechLead's list.

  After a restart, the item of a comment with no valid signature comes back only when the GitHost Sensor reads its Card
  (conductor#760). So the read key of such a comment stays until the Board Sensor read the Board (`board_read/1`). From
  then on it leaves with its item, as each other key does: when the comment goes, or when its Card is Done.

  **Bound:** in memory, a few keys for each item of the TechLead's list. A restart forgets it, except the keys that the
  TechLead read, which the StateKeeper reads back from the Action log (`restore/2`, conductor#534). Each item whose key
  no read row holds waits for a read again from the restart. The 30-day delete of the Action log bounds that read, and
  so the keys that wait for the first read of the Board. The Action log also gives the time of the last alert (`told/2`),
  so a restart sends no second one within the 6 hours.
  """

  alias Conductor.Core.Events.ToDoChanged
  alias Conductor.Core.OwnerTime
  alias Conductor.Core.Stops
  alias Conductor.Core.ToDo

  # The seconds between two alerts that the TechLead does not answer (conductor#782).
  @told_every 6 * 3600

  @typedoc """
  The list handed on, by its fingerprint and the keys of its items that need action; the list typed, with the time; the
  time each item waits for a read since, by key; the keys read; the keys that alerted the Owner; the fingerprint of the
  prompt of the TechLead's turn; the items of the last Clock Fact; the fingerprint of the last list read; whether
  the Board Sensor read the Board since the start; and the time of the last alert of the Owner.
  """
  @type t :: %{
          handed: %{fingerprint: String.t(), keys: [String.t()]} | nil,
          typed: %{fingerprint: String.t(), keys: [String.t()], at: DateTime.t()} | nil,
          waiting: %{String.t() => DateTime.t()},
          seen: MapSet.t(String.t()),
          alerted: MapSet.t(String.t()),
          turn: String.t() | nil,
          items: [map()],
          last_read: String.t() | nil,
          board_read?: boolean(),
          told_at: DateTime.t() | nil
        }

  @typedoc "The TechLead's state line, as the Engineers Sensor reads it: its hook, its time and the list its prompt names."
  @type line :: %{hook: String.t() | nil, at: DateTime.t() | nil, list: String.t() | nil} | nil

  @typedoc """
  A list that the TechLead read: its fingerprint, the key of each of its items that needs action, and the time of the
  Stop of its turn.
  """
  @type read :: %{fingerprint: String.t(), keys: [String.t()], at: DateTime.t()}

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
      items: [],
      last_read: nil,
      board_read?: false,
      told_at: nil
    }

  @doc """
  The value after a restart, with `keys` the key of each item that the TechLead read, from the Action log: each item
  of the TechLead's list with one of these keys counts as seen. The next Clock Fact drops each key that no item holds,
  but the key of a comment with no valid signature waits for `board_read/1`.
  """
  @spec restore(t(), [String.t()]) :: t()
  def restore(reads, keys), do: %{reads | seen: MapSet.union(reads.seen, MapSet.new(keys))}

  @doc """
  The value once the Board Sensor read the Board since the start: each comment with no valid signature on it has its
  item again, so the next Clock Fact drops the key of each other one (conductor#760).
  """
  @spec board_read(t()) :: t()
  def board_read(reads), do: %{reads | board_read?: true}

  @doc "The value after an alert of the Owner at `at`, nil for none: the next one comes 6 hours later at the earliest."
  @spec told(t(), DateTime.t() | nil) :: t()
  def told(reads, at), do: %{reads | told_at: at}

  @doc """
  At a Clock Fact at `now`, with `items` the TechLead's list and `line` its state line: the new value, the
  `ToDoChanged` Event of a list to type (none or one), and the items of the one alert of the Owner, none for no alert. An
  alert comes when an item that alerted nobody yet is in no read list `ack_within` seconds after it first joined the
  list, and names each such item, also one of an earlier alert. None comes within 6 hours of the last one.
  """
  @spec clock(t(), [map()], line(), {DateTime.t(), non_neg_integer()}) ::
          {t(), [ToDoChanged.t()], [{map(), DateTime.t()}]}
  def clock(reads, items, line, {now, ack_within}) do
    keys = Enum.map(items, &ToDo.key/1)
    reads = reads |> keep(items, keys) |> join(action_keys(items), now)

    late = if told_lately?(reads, now), do: [], else: late(reads, unread(reads, now, ack_within))

    {reads, changed} = reads |> alerted(late, now) |> hand(items, {line, now})
    {reads, changed, late}
  end

  defp told_lately?(%{told_at: nil}, _now), do: false
  defp told_lately?(%{told_at: at}, now), do: DateTime.diff(now, at) < @told_every

  # Each item of `unread` when one of them alerted nobody yet.
  defp late(reads, unread) do
    if Enum.all?(unread, fn {item, _at} -> MapSet.member?(reads.alerted, ToDo.key(item)) end),
      do: [],
      else: unread
  end

  defp alerted(reads, [], _now), do: reads

  defp alerted(reads, late, now) do
    keys = MapSet.new(late, fn {item, _at} -> ToDo.key(item) end)
    told(%{reads | alerted: MapSet.union(reads.alerted, keys)}, now)
  end

  @doc """
  What the one alert of `late`, the items of `clock/4`, tells the Owner (conductor#782): the act that ends it, the title
  of its subject, each item, and its Cause with the Actor who ends it.
  """
  @spec alert([{map(), DateTime.t()}, ...]) :: %{
          cause: String.t(),
          ender: String.t(),
          act: String.t(),
          title: String.t(),
          comment: String.t()
        }
  def alert(late),
    do: %{
      cause: "not-acknowledged",
      ender: Stops.ender(%{cause: "not-acknowledged"}),
      act:
        "Look at the TechLead's session: it did not read its to-do list in time. " <>
          "Answer its open dialog, or start it again.",
      title: "the TechLead does not answer",
      comment:
        "The TechLead did not see this on its to-do list in time:\n\n" <>
          ToDo.text(for({item, _joined_at} <- late, do: item))
    }

  # The records of the items of `items` only: an item whose Stop ended is done.
  defp keep(reads, items, keys) do
    set = MapSet.new(keys)

    %{
      reads
      | waiting: Map.take(reads.waiting, keys),
        seen: MapSet.filter(reads.seen, &(MapSet.member?(set, &1) or comes_back?(reads, &1))),
        alerted: MapSet.intersection(reads.alerted, set),
        items: items
    }
  end

  # True for the key of a comment whose item may come back with the first read of the Board after a restart.
  defp comes_back?(reads, key), do: not reads.board_read? and ToDo.unsigned_key?(key)

  # The keys of the items that need the TechLead to act (conductor#446).
  defp action_keys(items),
    do: for(item <- items, Stops.needs_action?(item), do: ToDo.key(item))

  # Each item that needs action and that no read list holds waits for a read from the first Clock Fact that shows it.
  defp join(reads, keys, now) do
    waiting =
      for key <- keys, not MapSet.member?(reads.seen, key), into: %{} do
        {key, Map.get(reads.waiting, key, now)}
      end

    %{reads | waiting: waiting}
  end

  # The list goes on to be typed when it holds a new item that needs action, the TechLead is between turns, and no
  # typed list waits for its read.
  defp hand(reads, items, {line, now}) do
    fingerprint = ToDo.fingerprint(items)

    if new_action?(reads, items) and reads.typed == nil and stop?(line) do
      event = %ToDoChanged{
        fingerprint: fingerprint,
        count: length(items),
        text: ToDo.text(for(item <- items, do: Map.put(item, :new, not seen?(reads, item)))),
        at: OwnerTime.format(now)
      }

      {%{reads | handed: %{fingerprint: fingerprint, keys: action_keys(items)}}, [event]}
    else
      {reads, []}
    end
  end

  defp seen?(reads, item), do: MapSet.member?(reads.seen, ToDo.key(item))

  # An item that needs action, that the TechLead did not read, and that no list handed on held.
  defp new_action?(reads, items) do
    handed = if reads.handed, do: reads.handed.keys, else: []
    Enum.any?(action_keys(items), &(not MapSet.member?(reads.seen, &1) and &1 not in handed))
  end

  defp stop?(%{hook: "Stop"}), do: true
  defp stop?(_line), do: false

  @doc """
  The value after the run of `tell_tech_lead` that typed the list `fingerprint` at `now`: when it is the list handed on,
  it is typed. Its items wait for a read since they joined the list.
  """
  @spec typed(t(), String.t(), DateTime.t()) :: t()
  def typed(%{handed: %{fingerprint: fingerprint, keys: keys}} = reads, fingerprint, now),
    do: %{reads | typed: %{fingerprint: fingerprint, keys: keys, at: now}}

  def typed(reads, _fingerprint, _now), do: reads

  @doc """
  The value after the TechLead's state line `line`, and the list it read, when the line shows the end of the turn of
  the list handed on: none or one. A list counts as read once.
  """
  @spec line(t(), line()) :: {t(), [read()]}
  def line(%{handed: %{fingerprint: fingerprint}, last_read: last} = reads, line)
      when fingerprint != last,
      do: turn(reads, line)

  def line(reads, _line), do: {reads, []}

  defp turn(%{handed: %{fingerprint: fingerprint}} = reads, %{
         hook: "UserPromptSubmit",
         list: fingerprint
       }),
       do: {%{reads | turn: fingerprint}, []}

  defp turn(%{handed: handed} = reads, %{hook: "Stop", at: %DateTime{} = at}) do
    if reads.turn == handed.fingerprint or after_typed?(reads.typed, at) do
      seen = MapSet.union(reads.seen, MapSet.new(handed.keys))

      {%{
         reads
         | typed: nil,
           turn: nil,
           seen: seen,
           waiting: Map.drop(reads.waiting, handed.keys),
           last_read: handed.fingerprint
       }, [%{fingerprint: handed.fingerprint, keys: handed.keys, at: at}]}
    else
      {reads, []}
    end
  end

  defp turn(reads, _line), do: {reads, []}

  defp after_typed?(%{at: typed_at}, at), do: DateTime.compare(at, typed_at) == :gt
  defp after_typed?(nil, _at), do: false

  @doc """
  The items of the Owner's list at `now`: one `not-acknowledged` item for each item of the TechLead's list that no
  read list held `ack_within` seconds after it joined the list (`Conductor.Core.ToDo.not_acknowledged/2`).
  """
  @spec owner_items(t(), DateTime.t(), non_neg_integer()) :: [map()]
  def owner_items(reads, now, ack_within),
    do: for({item, at} <- unread(reads, now, ack_within), do: ToDo.not_acknowledged(item, at))

  # Each item of the last list with the time it joined the list, when that is `ack_within` seconds or more before
  # `now`. Of the capacity signals, only one past its budget counts (conductor#782).
  defp unread(reads, now, ack_within) do
    for item <- reads.items,
        item.cause != "capacity" or item.state == :over,
        at = reads.waiting[ToDo.key(item)],
        at != nil,
        DateTime.diff(now, at) >= ack_within,
        do: {item, at}
  end
end
