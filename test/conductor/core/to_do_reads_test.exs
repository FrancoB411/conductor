defmodule Conductor.Core.ToDoReadsTest do
  # conductor#275: the rules that type the TechLead's to-do list between turns, record its read from the TechLead's
  # turn, and find each item that the TechLead did not see in time.
  use ExUnit.Case, async: true

  alias Conductor.Core.Events.ToDoChanged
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

      assert %ToDoChanged{count: 1, at: "2026-12-05 20:00 UTC"} = event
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

  describe "the read" do
    test "The prompt of the typed list, then the Stop of its turn, read the list" do
      {reads, event} = typed([item("conductor#1")])
      assert {reads, []} = ToDoReads.line(reads, prompt(2, event.fingerprint))
      assert {_reads, [read]} = ToDoReads.line(reads, stop(1))
      assert read == %{fingerprint: event.fingerprint, at: at(1)}
    end

    test "Boundaries: a Stop at the time of the typing reads nothing, a later one reads the list" do
      {reads, event} = typed([item("conductor#1")])
      assert {_reads, []} = ToDoReads.line(reads, stop(1))
      assert {_reads, [%{fingerprint: fingerprint}]} = ToDoReads.line(reads, stop(2))
      assert fingerprint == event.fingerprint
    end

    test "Zero: with no typed list, a Stop reads nothing" do
      assert {_reads, []} = ToDoReads.line(ToDoReads.new(), stop(2))
      assert {_reads, []} = ToDoReads.line(ToDoReads.new(), nil)
    end
  end

  describe "the item that the TechLead did not see" do
    test "It reaches the Owner once, ack_within seconds after it was typed" do
      items = [item("conductor#1")]
      {reads, _event} = typed(items)

      assert {reads, [], []} =
               ToDoReads.clock(reads, items, stop(-10), {at(1 + @within - 1), @within})

      assert ToDoReads.owner_items(reads, at(@within), @within) == []

      assert {reads, [], [{late, typed_at}]} =
               ToDoReads.clock(reads, items, stop(-10), {at(1 + @within), @within})

      assert late.card == "conductor#1"
      assert typed_at == at(1)

      assert [%{cause: "not-acknowledged"}] =
               ToDoReads.owner_items(reads, at(1 + @within), @within)

      assert {_reads, [], []} =
               ToDoReads.clock(reads, items, stop(-10), {at(2 + @within), @within})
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
end
