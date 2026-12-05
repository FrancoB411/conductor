defmodule Conductor.Core.RefactorListTest do
  @moduledoc "The weekly refactor list ranks the Score rows of a week, the lowest first (dendral/conductor#210)."

  use ExUnit.Case, async: true

  alias Conductor.Core.RefactorList

  doctest RefactorList

  defp row(card, score, round \\ 1),
    do: %{card: card, commit: "a", round: round, score: score, reason: "r", files: []}

  test "one Score ranks by Card and round, and the list holds the lowest Scores only" do
    rows =
      [row("c#2", 4), row("c#1", 4, 2), row("c#1", 4)] ++ for n <- 1..12, do: row("d##{n}", 8)

    ranked = RefactorList.rank(rows)

    assert length(ranked) == 10
    assert [{"c#1", 1}, {"c#1", 2}, {"c#2", 1} | _rest] = Enum.map(ranked, &{&1.card, &1.round})
  end

  test "the week before a Monday is the whole week before, at any time of that Monday" do
    assert RefactorList.last_week(~U[2026-12-07 00:00:00Z]).week == "2026-W49"
    assert RefactorList.last_week(~U[2026-12-13 23:59:59Z]).week == "2026-W49"
    assert RefactorList.last_week(~U[2026-12-14 00:00:00Z]).week == "2026-W50"
  end
end
