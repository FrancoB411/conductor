defmodule Conductor.Core.ToDoTest do
  # conductor#83: one to-do list mechanism, filtered by Role.
  use ExUnit.Case, async: true

  alias Conductor.Core.ToDo

  @now ~U[2026-12-04 15:30:00Z]

  defp stop(card, cause, minutes_ago, delayed_at \\ nil),
    do: %{
      card: card,
      cause: cause,
      began_at: DateTime.add(@now, -minutes_ago * 60),
      delayed_at: delayed_at
    }

  test "Zero: no open Stop gives two empty lists" do
    assert ToDo.for_role([], :owner, @now) == []
    assert ToDo.for_role([], :tech_lead, @now) == []
  end

  test "The Owner's list holds only the Delays, the oldest first" do
    open = [
      stop("conductor#2", "ci-failed", 20, @now),
      stop("conductor#1", "no-reason", 30, @now),
      stop("conductor#3", "ci-running", 5)
    ]

    assert [first, second] = ToDo.for_role(open, :owner, @now)
    assert {first.card, first.waits_on, first.time_left} == {"conductor#1", "stopped", -1200}
    assert {second.card, second.cause} == {"conductor#2", "ci-failed"}
  end

  test "The TechLead's list holds the Waits under budget, the least time left first, no budget last" do
    open = [
      stop("conductor#1", "session-not-ended", 60),
      stop("conductor#2", "ci-running", 5),
      stop("conductor#3", "ci-failed", 10),
      stop("conductor#4", "no-reason", 30, @now)
    ]

    assert [
             %{card: "conductor#3", time_left: 300},
             %{card: "conductor#2", time_left: 1500},
             %{card: "conductor#1", time_left: nil}
           ] = ToDo.for_role(open, :tech_lead, @now)
  end

  # A Card has one open Stop at most (the unique index of the stops table), so the Owner's list holds one Delay for each
  # Card at most, and never more Delays than Cards.
  test "Many: the Owner's list holds no more Delays than Cards, and no Card twice" do
    open = for n <- 1..20, do: stop("conductor##{n}", "no-reason", 15 + n, @now)
    list = ToDo.for_role(open, :owner, @now)

    assert length(list) <= length(Enum.uniq_by(open, & &1.card))
    assert Enum.uniq_by(list, & &1.card) == list
  end
end
