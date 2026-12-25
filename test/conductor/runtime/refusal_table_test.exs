defmodule Conductor.Runtime.RefusalTableTest do
  @moduledoc """
  The counts of the refusals (lib/conductor/runtime/state_keeper/refusal_table.ex, conductor#761): the saved sum of
  each rule equals its refusals, a failed write loses none, and the daily remover deletes the old days, also after a
  failed delete.
  """

  # Not async: the StateKeeper is a named process.
  use Conductor.DataCase, async: false
  use ExUnitProperties

  import Conductor.Test.APIRequests, only: [clock_fact: 1]
  import ExUnit.CaptureLog, only: [with_log: 1]

  alias Conductor.Core.Facts.BuildOrder
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.StateKeeper.RefusalTable
  alias Conductor.Runtime.Storage.RefusalCount
  alias Conductor.Runtime.Storage.RefusalCounts

  @now ~U[2026-12-25 12:00:00Z]
  @today ~D[2026-12-25]

  # The counts that wait after each of `refusals`, on top of `pending`.
  defp count(refusals, pending \\ %{}) do
    Enum.reduce(refusals, pending, fn {hook, rules, role}, pending ->
      RefusalTable.count(pending, hook, rules, role)
    end)
  end

  defp on_day(days_ago), do: DateTime.add(@now, -days_ago, :day)

  # Saves one refusal on each of the days `days_ago` before today.
  defp save_on(days_ago) do
    for days <- days_ago do
      counts = count([{"stop", ["checked"], :tech_lead}])
      assert RefusalTable.save(counts, on_day(days)) == %{}
    end
  end

  # The days that the table holds, the oldest first.
  defp saved_days do
    days = for {{day, _hook, _rule, _role}, _count} <- RefusalCounts.saved(), do: day
    Enum.sort(days, Date)
  end

  # The refusals of one day: each one with its hook, the rules that it broke, and its Role.
  defp refusals do
    list_of(
      tuple({
        member_of(["pre_tool_use", "stop", "post_tool_use"]),
        map(
          nonempty(list_of(member_of(["push_master", "card-title", "a session path"]))),
          &Enum.uniq/1
        ),
        member_of([:tech_lead, :engineer])
      }),
      max_length: 20
    )
  end

  property "many: for any set of refusals, the sum of each hook, rule and Role equals its refusals" do
    check all(days <- list_of(tuple({integer(0..6), refusals()}), max_length: 6)) do
      Repo.delete_all(RefusalCount)

      for {days_ago, refusals} <- days,
          do: assert(RefusalTable.save(count(refusals), on_day(days_ago)) == %{})

      expected =
        Enum.frequencies(
          for {_day, refusals} <- days,
              {hook, rules, role} <- refusals,
              rule <- rules,
              do: {hook, rule, Atom.to_string(role)}
        )

      assert {:ok, %{refusals: lines}} = RefusalTable.last(@now, 7)
      assert Map.new(lines, &{{&1.hook, &1.rule, &1.role}, &1.count}) == expected
      assert length(lines) == map_size(expected)
    end
  end

  test "zero: no refusal saves no row, and the read gives no line" do
    assert RefusalTable.save(%{}, @now) == %{}
    assert RefusalTable.last(@now, 1) == {:ok, %{from: @today, to: @today, refusals: []}}
  end

  test "many: the line with the highest count comes first, and a day before the first one does not count" do
    push = {"pre_tool_use", ["push_master"], :engineer}
    title = {"stop", ["card-title"], :tech_lead}
    assert RefusalTable.save(count([title, title, title, push]), on_day(1)) == %{}
    assert RefusalTable.save(count([push, push, title]), @now) == %{}

    assert {:ok, %{refusals: [%{rule: "push_master", count: 2}, %{rule: "card-title", count: 1}]}} =
             RefusalTable.last(@now, 1)

    assert {:ok, %{refusals: [%{rule: "card-title", count: 4}, %{rule: "push_master", count: 3}]}} =
             RefusalTable.last(@now, 2)
  end

  test "exceptions: a failed write keeps the counts, and the next one saves them with the newer ones" do
    push = {"pre_tool_use", ["push_master"], :engineer}
    RefusalCounts.refuse_writes()
    pending = RefusalTable.save(count([push]), @now)
    assert pending == count([push])
    RefusalCounts.allow_writes()

    assert RefusalTable.save(count([push], pending), @now) == %{}

    assert RefusalCounts.saved() == %{
             {@today, "pre_tool_use", "push_master", "engineer"} => 2
           }
  end

  test "zero: a delete with no old count deletes nothing" do
    assert RefusalTable.delete_before(@now) == :ok
    save_on([0])
    assert RefusalTable.delete_before(@now) == :ok
    assert saved_days() == [@today]
  end

  test "exceptions: a failed delete gives :error and keeps the rows, and the next one deletes them" do
    save_on([1, 0])
    RefusalCounts.refuse_deletes()
    {result, log} = with_log(fn -> RefusalTable.delete_before(@now) end)
    assert result == :error
    assert log =~ "could not delete the old counts of the refusals"
    assert saved_days() == [Date.add(@today, -1), @today]
    RefusalCounts.allow_deletes()

    assert RefusalTable.delete_before(@now) == :ok
    assert saved_days() == [@today]
  end

  test "exceptions: a failed read gives :error" do
    RefusalCounts.refuse_reads()
    {result, log} = with_log(fn -> RefusalTable.last(@now, 7) end)
    assert result == :error
    assert log =~ "could not read the counts of the refusals"
  end

  describe "the StateKeeper" do
    setup do
      :ok = Supervisor.terminate_child(Conductor.WorkSupervisor, StateKeeper)
      {:ok, _pid} = Supervisor.restart_child(Conductor.WorkSupervisor, StateKeeper)
      :ok
    end

    test "boundaries: deletes the days older than 56 days once a day" do
      save_on([57, 56, 0])

      # The daily delete waits for the order of the Build column (conductor#545).
      :ok = StateKeeper.update(%BuildOrder{order: []})
      clock_fact(@now)

      assert saved_days() == [Date.add(@today, -56), @today]
    end

    test "exceptions: a failed daily delete runs again at the next Clock Fact of the same day" do
      save_on([57, 0])
      RefusalCounts.refuse_deletes()
      :ok = StateKeeper.update(%BuildOrder{order: []})
      {_result, log} = with_log(fn -> clock_fact(@now) end)
      assert log =~ "could not delete the old counts of the refusals"
      assert saved_days() == [Date.add(@today, -57), @today]
      RefusalCounts.allow_deletes()

      clock_fact(DateTime.add(@now, 1))
      assert saved_days() == [@today]
    end

    test "zero: keeps a refusal that comes before the first Clock Fact, and gives no count before it" do
      :ok = StateKeeper.count_refusals("stop", ["checked"], :tech_lead)
      assert StateKeeper.refusals(7) == {:error, :read_failed}
      clock_fact(@now)

      assert {:ok, %{from: ~D[2026-12-25], to: @today, refusals: [%{rule: "checked", count: 1}]}} =
               StateKeeper.refusals(1)
    end
  end
end
