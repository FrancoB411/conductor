defmodule Conductor.Runtime.RefactorTableTest do
  @moduledoc """
  The two stores of the weekly refactor list keep their bounds (dendral/conductor#210; guides/architecture/capacity.md,
  rules 1 and 2): one Score row for each Card, commit and round, one list for each week, the lists of the 12 newest
  weeks, and the Score rows of the last 56 days.
  """

  use Conductor.DataCase, async: true

  alias Conductor.Runtime.StateKeeper.RefactorTable
  alias Conductor.Runtime.Storage.RefactorList
  alias Conductor.Runtime.Storage.ReviewScore

  # Mon 2026-12-07: the first pass of the week 2026-W50 saves the list of 2026-W49.
  @monday ~U[2026-12-07 15:00:00Z]

  defp row(card, score),
    do: %{
      card: card,
      commit: "a",
      round: 1,
      score: score,
      reason: "Why #{score}.",
      files: ["lib/x.ex"]
    }

  test "the same Score row recorded twice is one row" do
    in_week = DateTime.add(@monday, -5, :day)
    assert RefactorTable.record([row("c#1", 5)], in_week) == :ok
    assert RefactorTable.record([row("c#1", 5)], DateTime.add(in_week, 10, :second)) == :ok

    assert [%ReviewScore{recorded_at: ^in_week}] = Repo.all(ReviewScore)
  end

  test "the weekly pass saves one list for its week, however often it runs" do
    :ok = RefactorTable.record([row("c#1", 7), row("c#2", 5)], DateTime.add(@monday, -5, :day))
    :ok = RefactorTable.record([row("c#3", 1)], DateTime.add(@monday, 1, :hour))

    assert RefactorTable.weekly(@monday) == :ok
    assert RefactorTable.weekly(DateTime.add(@monday, 10, :second)) == :ok

    assert [%RefactorList{week: "2026-W49", items: items}] = Repo.all(RefactorList)
    assert Enum.map(items, & &1["card"]) == ["c#2", "c#1"]
    assert {:ok, %{week: "2026-W49", items: ^items}} = RefactorTable.newest()
  end

  test "the remover keeps the lists of the 12 newest weeks and the Score rows of the last 56 days" do
    old = DateTime.add(@monday, -57, :day)
    :ok = RefactorTable.record([row("c#old", 3)], old)
    :ok = RefactorTable.record([row("c#new", 3)], DateTime.add(@monday, -55, :day))

    for weeks <- 14..0//-1,
        do: :ok = RefactorTable.weekly(DateTime.add(@monday, -7 * weeks, :day))

    weeks = Repo.all(from(list in RefactorList, select: list.week, order_by: list.week))
    assert length(weeks) == 12
    assert List.last(weeks) == "2026-W49"
    assert Repo.all(from(score in ReviewScore, select: score.card)) == ["c#new"]
  end

  test "before the first weekly pass the list is empty" do
    assert RefactorTable.newest() == {:ok, %{week: nil, items: []}}
  end
end
