defmodule Conductor.Core.ToDoReadsTest do
  # conductor#275: the rules that type the TechLead's to-do list between turns, record its read from the TechLead's
  # turn, and find each item that the TechLead did not see in time.
  use ExUnit.Case, async: true

  alias Conductor.Core.Events.ToDoChanged
  alias Conductor.Core.Stops
  alias Conductor.Core.ToDo
  alias Conductor.Core.ToDoReads

  @t0 ~U[2026-12-05 20:00:00Z]
  @within 600

  defp item(card, cause \\ "ci-failed"),
    do: %{
      card: card,
      stop: 1,
      cause: cause,
      waits_on: "CI failed",
      text: nil,
      since: @t0,
      delayed_at: nil,
      time_left: 600
    }

  defp at(seconds), do: DateTime.add(@t0, seconds)
  defp stop(seconds), do: %{hook: "Stop", at: at(seconds), list: nil}
  defp prompt(seconds, list), do: %{hook: "UserPromptSubmit", at: at(seconds), list: list}

  # A list handed on at t0 and typed at 1 second.
  defp typed(items) do
    {reads, [event], []} = ToDoReads.clock(ToDoReads.new(), items, stop(-10), {@t0, @within})
    {ToDoReads.typed(reads, event.fingerprint, at(1)), event}
  end

  describe "the list to type" do
    test "Zero: an empty list goes on to nobody" do
      assert {_reads, [], []} = ToDoReads.clock(ToDoReads.new(), [], stop(-10), {@t0, @within})
    end

    test "One: a new list goes on once, with its fingerprint, count, text and time" do
      items = [item("conductor#1")]
      {reads, [event], []} = ToDoReads.clock(ToDoReads.new(), items, stop(-10), {@t0, @within})

      assert %ToDoChanged{count: 1, at: "2026-12-05 3:00 PM EST"} = event
      assert event.fingerprint == ToDo.fingerprint(items)
      assert event.text =~ "NEW conductor#1 "

      assert {_reads, [], []} = ToDoReads.clock(reads, items, stop(-10), {at(1), @within})
    end

    test "Interfaces: no list goes on during a turn, nor with no state line" do
      items = [item("conductor#1")]

      assert {_r, [], []} =
               ToDoReads.clock(ToDoReads.new(), items, prompt(-5, nil), {@t0, @within})

      assert {_r, [], []} = ToDoReads.clock(ToDoReads.new(), items, nil, {@t0, @within})
    end

    test "Many: a list that changes while a typed list waits for its read goes on after the read" do
      {reads, _event} = typed([item("conductor#1")])
      both = [item("conductor#1"), item("conductor#2")]
      assert {reads, [], []} = ToDoReads.clock(reads, both, stop(-10), {at(5), @within})

      {reads, [_read]} = ToDoReads.line(reads, stop(30))
      assert {_reads, [event], []} = ToDoReads.clock(reads, both, stop(30), {at(31), @within})
      assert event.text =~ "NEW conductor#2 "
      refute event.text =~ "NEW conductor#1 "
    end

    test "Exceptions: a run that typed another list marks nothing typed" do
      {reads, [_event], []} =
        ToDoReads.clock(ToDoReads.new(), [item("conductor#1")], stop(-10), {@t0, @within})

      assert ToDoReads.typed(reads, "v1:other", at(1)) == reads
    end
  end

  # conductor#446: only a new item that needs the TechLead to act types the list.
  describe "the quiet item" do
    test "Zero: a list of quiet items goes on to nobody, and waits for no read" do
      items = [item("conductor#1", "ci-running"), item("conductor#2", "engineer-waiting")]
      {reads, [], []} = ToDoReads.clock(ToDoReads.new(), items, stop(-10), {@t0, @within})

      assert reads.waiting == %{}
      assert {_r, [], []} = ToDoReads.clock(reads, items, stop(-10), {at(2 * @within), @within})
      assert ToDoReads.owner_items(reads, at(2 * @within), @within) == []
    end

    test "One: a quiet item that turns into one that needs action goes on once, with the whole list" do
      quiet = [item("conductor#1", "ci-running"), item("conductor#2", "ci-running")]
      {reads, [], []} = ToDoReads.clock(ToDoReads.new(), quiet, stop(-10), {@t0, @within})

      red = [%{item("conductor#1") | since: at(60)}, item("conductor#2", "ci-running")]
      assert {reads, [event], []} = ToDoReads.clock(reads, red, stop(-10), {at(60), @within})
      assert event.count == 2
      assert event.text =~ "NEW conductor#1 "
      assert event.text =~ "NEW conductor#2 "

      assert {_reads, [], []} = ToDoReads.clock(reads, red, stop(-10), {at(70), @within})
    end

    test "Boundaries: a machine's quiet Wait past its time budget stays on the TechLead's list and needs action, and never reaches the Owner as a Delay (conductor#650)" do
      wait = %{card: "conductor#1", id: 1, cause: "ci-running", text: "CI runs.", began_at: @t0}
      budget = Stops.time_left(wait, @t0)
      tech_lead = fn at -> ToDo.for_role([wait], :tech_lead, at) end

      # Under its budget, the Wait is on the TechLead's list only, and waits for no read.
      {reads, [], []} =
        ToDoReads.clock(ToDoReads.new(), tech_lead.(@t0), stop(-10), {@t0, @within})

      before = at(budget - 1)

      assert {reads, [], []} =
               ToDoReads.clock(reads, tech_lead.(before), stop(-10), {before, @within})

      assert ToDoReads.owner_items(reads, before, @within) == []
      refute :delayed in Stops.notices(wait, [], before)
      assert ToDo.for_role([wait], :owner, before) == []

      # At its budget, the StateKeeper saves the Delay. CI ends the Stop, not the Owner: the Wait stays on the
      # TechLead's list, which now needs the TechLead to act, so Conductor types it.
      assert :delayed in Stops.notices(wait, [], at(budget))
      delayed = Map.put(wait, :delayed_at, at(budget))

      assert ToDo.for_role([delayed], :owner, at(budget)) == []

      assert [%{cause: "ci-running", ender: "ci"} = item] =
               ToDo.for_role([delayed], :tech_lead, at(budget))

      assert Stops.needs_action?(item)
      assert Stops.alert(delayed) =~ "CI did not end it in time: the TechLead must act."

      assert {_reads, [event], []} =
               ToDoReads.clock(reads, [item], stop(-10), {at(budget), @within})

      assert event.text =~ "NEW conductor#1 "
    end

    test "Many: a quiet item that joins, or an item that leaves, after a read types nothing" do
      {reads, _event} = typed([item("conductor#1"), item("conductor#2")])
      {reads, [_read]} = ToDoReads.line(reads, stop(30))

      joined = [item("conductor#1"), item("conductor#2"), item("conductor#3", "ci-running")]
      assert {reads, [], []} = ToDoReads.clock(reads, joined, stop(30), {at(40), @within})

      left = [item("conductor#1"), item("conductor#3", "ci-running")]
      assert {_reads, [], []} = ToDoReads.clock(reads, left, stop(30), {at(50), @within})
    end
  end

  describe "the read" do
    test "The prompt of the typed list, then the Stop of its turn, read the list" do
      {reads, event} = typed([item("conductor#1")])
      assert {reads, []} = ToDoReads.line(reads, prompt(2, event.fingerprint))
      assert {_reads, [read]} = ToDoReads.line(reads, stop(1))

      assert read == %{
               fingerprint: event.fingerprint,
               keys: [ToDo.key(item("conductor#1"))],
               at: at(1)
             }
    end

    test "Boundaries: a Stop at the time of the typing reads nothing, a later one reads the list" do
      {reads, event} = typed([item("conductor#1")])
      assert {_reads, []} = ToDoReads.line(reads, stop(1))
      assert {_reads, [%{fingerprint: fingerprint}]} = ToDoReads.line(reads, stop(2))
      assert fingerprint == event.fingerprint
    end

    test "After a restart, the turn of a list handed on reads it, also when its job typed nothing" do
      items = [item("conductor#1")]
      {reads, [event], []} = ToDoReads.clock(ToDoReads.new(), items, stop(-10), {@t0, @within})
      assert {reads, []} = ToDoReads.line(reads, stop(2))
      assert {reads, []} = ToDoReads.line(reads, prompt(3, event.fingerprint))
      assert {reads, [_read]} = ToDoReads.line(reads, stop(4))
      assert {_reads, []} = ToDoReads.line(reads, stop(5))
      assert {_r, [], []} = ToDoReads.clock(reads, items, stop(5), {at(@within), @within})
    end

    test "After a restart, the last list read stays read, and a changed list marks only its new item" do
      # conductor#534: the TechLead read 3 Waits, and a 4th joined the list during the restart.
      three = [item("conductor#1"), item("conductor#2"), item("conductor#3")]
      reads = ToDoReads.restore(ToDoReads.new(), Enum.map(three, &ToDo.key/1))

      assert {reads, [], []} = ToDoReads.clock(reads, three, stop(-10), {@t0, @within})
      assert {reads, [], []} = ToDoReads.clock(reads, three, stop(-10), {at(@within), @within})

      four = three ++ [item("conductor#4")]

      assert {_reads, [event], []} =
               ToDoReads.clock(reads, four, stop(-10), {at(@within + 1), @within})

      assert event.text =~ "NEW conductor#4 "

      for card <- ~w(conductor#1 conductor#2 conductor#3),
          do: refute(event.text =~ "NEW #{card} ")
    end

    test "After a restart, a Wait whose key no read row holds stays unread" do
      one = [item("conductor#1")]
      reads = ToDoReads.restore(ToDoReads.new(), Enum.map(one, &ToDo.key/1))
      three = one ++ [item("conductor#2"), item("conductor#3")]

      assert {reads, [event], []} = ToDoReads.clock(reads, three, stop(-10), {@t0, @within})
      assert event.text =~ "NEW conductor#2 "
      assert event.text =~ "NEW conductor#3 "
      refute event.text =~ "NEW conductor#1 "

      # Only the 2 new Waits wait for a read; the read Wait never reaches the Owner.
      assert {_reads, [], late} = ToDoReads.clock(reads, three, stop(-10), {at(@within), @within})
      assert Enum.map(late, fn {late, _at} -> late.card end) == ["conductor#2", "conductor#3"]
    end

    test "A key of a Wait that is no longer on the list marks nothing read" do
      gone = %{item("conductor#1") | since: at(-60)}
      reads = ToDoReads.restore(ToDoReads.new(), [ToDo.key(gone)])

      assert {reads, [event], []} =
               ToDoReads.clock(reads, [item("conductor#1")], stop(-10), {@t0, @within})

      assert event.text =~ "NEW conductor#1 "
      assert reads.seen == MapSet.new()
    end

    test "The TechLead's turn reads the key of each Wait that needs action, and no quiet Wait" do
      items = [item("conductor#1"), item("conductor#2"), item("conductor#3", "ci-running")]
      {reads, event} = typed(items)
      assert {_reads, [read]} = ToDoReads.line(reads, stop(30))

      assert read == %{
               fingerprint: event.fingerprint,
               keys: Enum.map(Enum.take(items, 2), &ToDo.key/1),
               at: at(30)
             }
    end

    test "After a restart, a quiet Wait that the TechLead read and that now needs action is typed as new" do
      quiet = item("conductor#2", "ci-running")
      {reads, _event} = typed([item("conductor#1"), quiet])
      {_reads, [read]} = ToDoReads.line(reads, stop(30))

      reads = ToDoReads.restore(ToDoReads.new(), read.keys)

      # "No CI started after" passes: the same Stop, so the same key, now needs the TechLead to act.
      past = %{quiet | text: "No CI started on commit abc after 5 min."}
      assert Stops.needs_action?(past)

      assert {_reads, [event], []} =
               ToDoReads.clock(reads, [item("conductor#1"), past], stop(30), {at(40), @within})

      assert event.text =~ "NEW conductor#2 "
      refute event.text =~ "NEW conductor#1 "
    end

    test "Exceptions: the prompt of another list, a tool call or no line reads nothing" do
      {reads, _event} = typed([item("conductor#1")])
      assert {^reads, []} = ToDoReads.line(reads, prompt(2, "another-list"))
      assert {^reads, []} = ToDoReads.line(reads, %{hook: "PreToolUse", at: at(2), list: nil})
      assert {^reads, []} = ToDoReads.line(reads, nil)
    end

    test "Zero: with no typed list, a Stop reads nothing" do
      assert {_reads, []} = ToDoReads.line(ToDoReads.new(), stop(2))
      assert {_reads, []} = ToDoReads.line(ToDoReads.new(), nil)
    end
  end

  describe "the item that the TechLead did not see" do
    test "It reaches the Owner once, ack_within seconds after it joined the list" do
      items = [item("conductor#1")]
      {reads, _event} = typed(items)

      assert {reads, [], []} =
               ToDoReads.clock(reads, items, stop(-10), {at(@within - 1), @within})

      assert ToDoReads.owner_items(reads, at(@within - 1), @within) == []

      assert {reads, [], [{late, joined_at}]} =
               ToDoReads.clock(reads, items, stop(-10), {at(@within), @within})

      assert late.card == "conductor#1"
      assert joined_at == @t0

      assert [%{cause: "not-acknowledged", since: @t0}] =
               ToDoReads.owner_items(reads, at(@within), @within)

      assert {_reads, [], []} =
               ToDoReads.clock(reads, items, stop(-10), {at(@within + 1), @within})
    end

    # conductor#782: the Owner has one act for all of them, a look at the TechLead's session.
    test "Many: all unread items give one alert, and the next alert comes 6 hours later at the earliest" do
      one = [item("conductor#1")]
      two = [item("conductor#1"), item("conductor#2")]
      three = two ++ [item("conductor#3")]
      names = fn late -> Enum.map(late, fn {item, _at} -> item.card end) end
      hours = fn n -> at(n * 3600) end

      {reads, [], []} = ToDoReads.clock(ToDoReads.new(), two, nil, {@t0, @within})
      {reads, [], late} = ToDoReads.clock(reads, two, nil, {at(@within), @within})
      assert names.(late) == ["conductor#1", "conductor#2"]

      # A third item turns late within the 6 hours: it waits for their end, and is not lost.
      {reads, [], []} = ToDoReads.clock(reads, three, nil, {hours.(1), @within})
      {reads, [], []} = ToDoReads.clock(reads, three, nil, {hours.(2), @within})
      last = at(@within + 6 * 3600)
      {reads, [], []} = ToDoReads.clock(reads, three, nil, {DateTime.add(last, -1), @within})
      {reads, [], late} = ToDoReads.clock(reads, three, nil, {last, @within})
      assert names.(late) == ["conductor#1", "conductor#2", "conductor#3"]

      # The same items alert no second time.
      assert {_reads, [], []} = ToDoReads.clock(reads, one, nil, {hours.(24), @within})
    end

    test "After a restart, the time of the last alert still holds the next one back" do
      items = [item("conductor#1")]
      reads = ToDoReads.told(ToDoReads.new(), at(-3600))
      {reads, [], []} = ToDoReads.clock(reads, items, nil, {@t0, @within})
      assert {reads, [], []} = ToDoReads.clock(reads, items, nil, {at(@within), @within})
      assert [_item] = ToDoReads.owner_items(reads, at(@within), @within)
      assert {_reads, [], [_late]} = ToDoReads.clock(reads, items, nil, {at(5 * 3600), @within})
    end

    test "Exceptions: a list that Conductor never typed reaches the Owner too" do
      items = [item("conductor#1")]

      # A turn that never ends, or no TechLead session at all: nothing goes on to be typed.
      for line <- [prompt(-5, nil), nil] do
        {reads, [], []} = ToDoReads.clock(ToDoReads.new(), items, line, {@t0, @within})

        assert {_r, [], [{%{card: "conductor#1"}, @t0}]} =
                 ToDoReads.clock(reads, items, line, {at(@within), @within})
      end

      # A list handed on whose job ObanUniqueJob dropped: it is never typed.
      {reads, [_event], []} = ToDoReads.clock(ToDoReads.new(), items, stop(-10), {@t0, @within})

      assert {_r, [], [{%{card: "conductor#1"}, @t0}]} =
               ToDoReads.clock(reads, items, stop(-10), {at(@within), @within})
    end

    test "A read item, or an item whose Stop ended, never reaches the Owner" do
      items = [item("conductor#1")]
      {reads, _event} = typed(items)
      {read, [_read]} = ToDoReads.line(reads, stop(30))

      assert {_r, _changed, []} =
               ToDoReads.clock(read, items, stop(30), {at(2 * @within), @within})

      assert {ended, _changed, []} = ToDoReads.clock(reads, [], stop(-10), {at(5), @within})
      assert ended.waiting == %{}
    end
  end

  # conductor#760: after a restart, the item comes back only when the GitHost Sensor reads its Card.
  test "After a restart, an unsigned comment that the TechLead read is not typed again" do
    [item] = ToDo.unsigned(%{"c#1" => [7]}, :tech_lead)
    reads = ToDoReads.restore(ToDoReads.new(), [ToDo.key(item)])

    assert {reads, [], []} = ToDoReads.clock(reads, [], stop(-10), {@t0, @within})
    assert {_reads, [], []} = ToDoReads.clock(reads, [item], stop(-10), {at(1), @within})

    [other] = ToDo.unsigned(%{"c#1" => [8]}, :tech_lead)

    assert {_reads, [_typed], []} =
             ToDoReads.clock(reads, [item, other], stop(-10), {at(1), @within})
  end

  # conductor#760: the bound of the read keys of the unsigned comments.
  test "Once the Board was read, the key of an unsigned comment leaves with its item" do
    items = ToDo.unsigned(%{"c#1" => Enum.to_list(1..100)}, :tech_lead)
    [kept | _gone] = items

    # The keys that the TechLead read before a restart: the comment of `kept` is still on its Card.
    reads = ToDoReads.restore(ToDoReads.new(), Enum.map(items, &ToDo.key/1))
    {reads, [], []} = ToDoReads.clock(reads, [], stop(-10), {@t0, @within})
    assert MapSet.size(reads.seen) == 100

    reads = ToDoReads.board_read(reads)
    {reads, [], []} = ToDoReads.clock(reads, [kept], stop(-10), {at(1), @within})
    assert reads.seen == MapSet.new([ToDo.key(kept)])

    # Its Card is Done, or a person deleted the comment.
    {reads, [], []} = ToDoReads.clock(reads, [], stop(-10), {at(2), @within})
    assert reads.seen == MapSet.new()
  end
end
