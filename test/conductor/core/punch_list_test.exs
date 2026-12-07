defmodule Conductor.Core.PunchListTest do
  # dendral/conductor#94: the Punch list ranks each Cause by its total time, and an open Stop counts to now.
  use ExUnit.Case, async: true

  alias Conductor.Core.PunchList

  doctest PunchList

  @now ~U[2026-12-03 15:00:00Z]

  defp stop(card, cause, began_minutes_ago, ended_minutes_ago) do
    %{
      card: card,
      cause: cause,
      began_at: DateTime.add(@now, -began_minutes_ago * 60),
      ended_at: ended_minutes_ago && DateTime.add(@now, -ended_minutes_ago * 60)
    }
  end

  test "each Cause comes once, the most total time first, and an open Stop counts to now" do
    stops = [
      stop("c#1", "ci-failed", 120, 110),
      stop("c#2", "ci-failed", 100, 80),
      stop("c#3", "ci-failed", 70, 40),
      stop("c#4", "owner-decision", 50, nil)
    ]

    assert [
             %{cause: "owner-decision", seconds: 3000, stops: 1},
             %{cause: "ci-failed", seconds: 3600, stops: 3}
           ] = PunchList.rank(stops, @now) |> Enum.sort_by(& &1.cause, :desc)

    assert [%{cause: "ci-failed"}, %{cause: "owner-decision"}] = PunchList.rank(stops, @now)
  end

  test "a Cause names its 3 longest Cards, each with the total of its Stops of that Cause" do
    stops = [
      stop("c#1", "no-reason", 100, 99),
      stop("c#2", "no-reason", 100, 90),
      stop("c#2", "no-reason", 50, 40),
      stop("c#3", "no-reason", 100, 95),
      stop("c#4", "no-reason", 100, 97)
    ]

    assert [%{seconds: 1740, stops: 5, cards: cards}] = PunchList.rank(stops, @now)

    assert cards == [
             %{card: "c#2", seconds: 1200},
             %{card: "c#3", seconds: 300},
             %{card: "c#4", seconds: 180}
           ]
  end

  test "an open Stop that began after now counts 0 seconds, and no Stops give an empty list" do
    assert [%{seconds: 0}] = PunchList.rank([stop("c#1", "ci-running", -5, nil)], @now)
    assert PunchList.rank([], @now) == []
  end

  test "a tie of total time ranks the Causes by name" do
    stops = [stop("c#1", "ci-running", 10, 0), stop("c#2", "ci-failed", 10, 0)]
    assert [%{cause: "ci-failed"}, %{cause: "ci-running"}] = PunchList.rank(stops, @now)
  end
end
