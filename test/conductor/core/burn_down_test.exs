defmodule Conductor.Core.BurnDownTest do
  @moduledoc """
  The daily burn-down of the roadmap milestone (conductor#182; `Conductor.Core.BurnDown`): one row for each day of the Owner's time zone (conductor#417),
  no row for a missed day, and a table of 30 rows or fewer after any uptime (guides/architecture/capacity.md, "The
  Burn-down"). The StateKeeper writes the table through `StateKeeper.BurnDownTable`.
  """

  use Conductor.DataCase, async: true

  alias Conductor.Core.BurnDown
  alias Conductor.Runtime.StateKeeper.BurnDownTable

  doctest Conductor.Core.BurnDown

  @milestone %{title: "Feature parity", open: 33, closed: 2}
  @day ~D[2026-12-07]

  describe "row/2" do
    test "One: the row of a day counts the milestone's Cards, closed and open" do
      assert BurnDown.row(@milestone, ~U[2026-12-07 15:00:00Z]) ==
               %{day: @day, total: 35, closed: 2, open: 33}
    end

    test "Zero: a milestone with no Card gives a row of zeros" do
      assert BurnDown.row(%{title: "Empty", open: 0, closed: 0}, ~U[2026-12-07 05:00:00Z]) ==
               %{day: @day, total: 0, closed: 0, open: 0}
    end
  end

  describe "due?/2" do
    test "Simple: a day with no count is due; the day already counted is not" do
      assert BurnDown.due?(nil, ~U[2026-12-07 05:00:00Z])
      assert BurnDown.due?(~D[2026-12-06], ~U[2026-12-07 05:00:00Z])
      refute BurnDown.due?(@day, ~U[2026-12-08 04:59:59Z])
    end

    test "Boundaries: the Owner's day starts at the Owner's midnight, not at midnight UTC" do
      # 7:59 PM EST on Dec 6 is 00:59 UTC on Dec 7: the Owner's Dec 6 is counted, so nothing is due.
      refute BurnDown.due?(~D[2026-12-06], ~U[2026-12-07 00:59:00Z])
      assert BurnDown.due?(~D[2026-12-06], ~U[2026-12-07 05:00:00Z])
    end
  end

  describe "oldest_kept/1" do
    test "Boundaries: the table keeps the day and the 29 days before it" do
      assert BurnDown.oldest_kept(@day) == ~D[2026-11-08]
      assert Date.diff(@day, BurnDown.oldest_kept(@day)) + 1 == 30
    end
  end

  describe "the table (StateKeeper.BurnDownTable)" do
    test "Many: after 40 days of counts the table holds 30 rows or fewer, the newest 30 days" do
      for n <- 0..39 do
        now = DateTime.new!(Date.add(~D[2026-11-01], n), ~T[05:00:10], "Etc/UTC")
        assert BurnDownTable.save(BurnDown.row(@milestone, now), now) == :ok
      end

      assert {:ok, rows} = BurnDownTable.all()
      assert length(rows) <= 30
      assert length(rows) == 30
      assert hd(rows).day == ~D[2026-11-11]
      assert List.last(rows).day == ~D[2026-12-10]
    end

    test "Boundaries: a second count of the same day saves no second row, and a missed day stays missing" do
      first = ~U[2026-12-05 05:00:10Z]
      :ok = BurnDownTable.save(BurnDown.row(@milestone, first), first)

      later = ~U[2026-12-05 12:00:00Z]
      :ok = BurnDownTable.save(BurnDown.row(%{@milestone | open: 30, closed: 5}, later), later)

      after_gap = ~U[2026-12-07 05:00:10Z]
      :ok = BurnDownTable.save(BurnDown.row(@milestone, after_gap), after_gap)

      assert {:ok, [%{day: ~D[2026-12-05], open: 33}, %{day: ~D[2026-12-07]}]} =
               BurnDownTable.all()
    end
  end
end
