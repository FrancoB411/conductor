defmodule Conductor.Core.MeasuresTest do
  # dendral/conductor#94: each measure has the value that a hand count of the same data gives.
  use ExUnit.Case, async: true

  alias Conductor.Core.Measures

  doctest Measures

  @monday ~U[2026-11-30 00:00:00Z]

  defp at(day, hour, minute \\ 0),
    do: @monday |> DateTime.add(day, :day) |> DateTime.add(hour * 3600 + minute * 60)

  defp merge(card, build_at, merged_at, opts \\ []),
    do: %{
      card: card,
      title: Keyword.get(opts, :title, "Feature (#{card})"),
      build_at: build_at,
      merged_at: merged_at,
      reversible: Keyword.get(opts, :reversible, true),
      deploy_failed: Keyword.get(opts, :deploy_failed, false)
    }

  defp stop(began_at, ended_at, ended_by),
    do: %{
      card: "c#9",
      cause: "owner-decision",
      began_at: began_at,
      ended_at: ended_at,
      ended_by: ended_by
    }

  defp inputs(fields),
    do:
      Map.merge(
        %{
          period: "2026-W49",
          from: @monday,
          to: DateTime.add(@monday, 7, :day),
          merges: [],
          later: [],
          stops: [],
          tokens: %{},
          histories: %{},
          owner_messages: 0
        },
        fields
      )

  defp values(inputs), do: inputs |> Measures.compute() |> Map.new(&{&1.name, &1.value})

  # A recorded week: 4 merges, one reverted, one fixed, one whose Deploy failed; 3 Stops; token counts of 2 Cards; the
  # Owner's moves and one Owner merge; 6 lines of the Owner.
  test "each measure of a recorded week has the value of a hand count" do
    a = merge("c#1", at(0, 9), at(0, 11))
    b = merge("c#2", at(1, 9), at(1, 15))
    c = merge("c#3", at(2, 9), at(2, 10))
    d = merge("c#4", at(3, 9), at(3, 17), deploy_failed: true, reversible: false)

    later = [
      # A revert of c#1 and a fix of c#3 merge later; a title that names c#30 names no Card here.
      %{title: ~s[Revert "Feature (c#1)"], merged_at: at(4, 9)},
      %{title: "Fix the button of c#3", merged_at: at(4, 10)},
      %{title: "Fix c#30", merged_at: at(4, 11)},
      # A fix that merged before c#2 does not follow it.
      %{title: "Fix c#2", merged_at: at(1, 8)}
    ]

    stops = [
      stop(at(0, 10), at(0, 10, 30), "owner"),
      stop(at(1, 10), at(1, 11), "engineer"),
      stop(at(2, 10), at(2, 10, 10), "owner")
    ]

    histories = %{
      "c#1" => %{owner_moves: 1, owner_merged?: false},
      "c#2" => %{owner_moves: 2, owner_merged?: true},
      "c#4" => %{owner_moves: 1, owner_merged?: true}
    }

    values =
      values(
        inputs(%{
          merges: [a, b, c, d],
          later: later,
          stops: stops,
          tokens: %{"c#1" => 1000, "c#3" => 3001},
          histories: histories,
          owner_messages: 6
        })
      )

    # Lead times 2 h, 6 h, 1 h, 8 h: the median of the two middle ones is 4 h; the slowest is c#4.
    assert values["lead_time"] == %{median: 14_400, slowest: %{card: "c#4", seconds: 28_800}}
    # 3 merges went live in 7 days.
    assert values["deploy_frequency"] == 0.43
    # c#1 reverted, c#3 fixed, c#4 failed its Deploy: 3 of 4.
    assert values["change_failure_rate"] == 0.75
    # Stops of 30, 60 and 10 minutes.
    assert values["time_to_restore"] == %{median: 1800, longest: 3600}
    # 2 Stops the Owner ended, 4 Owner moves, 2 Owner merges, over 4 Cards.
    assert values["owner_touches_per_card"] == 2.0
    # 4001 tokens over the 2 Cards with a recorded session.
    assert values["tokens_per_card"] == 2000.5
    # 6 lines over 3 reversible merges.
    assert values["owner_messages_per_card"] == 2.0
    # The reversible Cards c#1, c#2 and c#3: 3 Owner moves, and the Owner merged c#2.
    assert values["owner_moves"] == 3
    assert values["owner_merges"] == 1
  end

  test "each measure names its goal, and the Owner's counts name their targets" do
    measures = Map.new(Measures.compute(inputs(%{})), &{&1.name, &1})

    assert for({name, %{goal: "Speed"}} <- measures, do: name) |> Enum.sort() ==
             ["deploy_frequency", "lead_time", "tokens_per_card"]

    assert map_size(measures) == 9
    assert measures["owner_messages_per_card"].target == 2
    assert measures["owner_moves"].target == 0
    assert measures["owner_merges"].target == 0
    assert measures["lead_time"].target == nil
  end

  test "a measure with no data is not measured, and a count stays a count" do
    values = values(inputs(%{owner_messages: :not_measured}))

    for name <-
          ~w(lead_time change_failure_rate time_to_restore owner_touches_per_card tokens_per_card owner_messages_per_card),
        do: assert(values[name] == :not_measured, name)

    assert values["deploy_frequency"] == 0.0
    assert values["owner_moves"] == 0
    assert values["owner_merges"] == 0
  end

  test "a day counts its merges per one day, and a lead time of one merge is its own median" do
    day = inputs(%{from: at(0, 0), to: at(1, 0), merges: [merge("c#1", at(0, 9), at(0, 9, 30))]})
    values = values(day)
    assert values["deploy_frequency"] == 1.0
    assert values["lead_time"] == %{median: 1800, slowest: %{card: "c#1", seconds: 1800}}
  end

  test "the periods of a Monday are the Sunday before and the week before, in the Owner's time zone" do
    # 00:00:05 EST on Monday 2027-01-04.
    assert [%{period: "2027-01-03"}, %{period: "2026-W53"}] =
             Measures.due(~U[2027-01-04 05:00:05Z])
  end

  test "a day at a summer-time switch lasts 23 or 25 hours, and counts its merges per one day" do
    # Sun 2026-03-08 springs forward; Sun 2026-11-01 falls back.
    [spring, _week] = Measures.due(~U[2026-03-09 12:00:00Z])
    assert DateTime.diff(spring.to, spring.from, :hour) == 23
    [fall, _week] = Measures.due(~U[2026-11-02 12:00:00Z])
    assert DateTime.diff(fall.to, fall.from, :hour) == 25

    merge = merge("c#1", DateTime.add(spring.from, 3600), DateTime.add(spring.from, 7200))
    values = values(inputs(%{from: spring.from, to: spring.to, merges: [merge]}))
    assert values["deploy_frequency"] == 1.0
  end
end
