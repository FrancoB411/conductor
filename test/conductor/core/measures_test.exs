defmodule Conductor.Core.MeasuresTest do
  # dendral/conductor#94, conductor#581, conductor#611: each of the seven measures has the value that a hand count of
  # the same data gives, a measure with no data is not measured, never zero, and each hour of today is the measures of
  # its hour.
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Conductor.Core.Measures

  doctest Measures

  # Thu 2026-12-17, the Owner's midnight.
  @from ~U[2026-12-17 05:00:00Z]

  # The time `hour`:`minute` from the Owner's midnight; a negative hour is the day before.
  defp at(hour, minute \\ 0), do: DateTime.add(@from, hour * 3600 + minute * 60)

  defp merge(card, merged_at, ci \\ "success"), do: %{card: card, merged_at: merged_at, ci: ci}

  defp ci_stop(card, began_at, minutes, cause \\ "ci-running"),
    do: %{
      card: card,
      cause: cause,
      began_at: began_at,
      ended_at: DateTime.add(began_at, minutes * 60)
    }

  defp inputs(fields),
    do:
      Map.merge(
        %{
          from: @from,
          to: at(24),
          merges: [],
          starts: %{},
          stops: [],
          delays: [],
          owner_messages: [],
          page_loads: []
        },
        fields
      )

  defp values(inputs), do: inputs |> Measures.compute() |> Map.new(&{&1.name, &1.value})

  # A recorded day: 4 merges, one with a red master; the starts of 3 Cards; their CI waits; 2 Delays; 6 Owner lines.
  test "each measure of a recorded day has the value of a hand count" do
    merges = [
      merge("c#1", at(10)),
      merge("c#2", at(11), "failure"),
      merge("c#3", at(12)),
      # A merge commit whose CI still runs is not red.
      merge("c#4", at(13), "pending")
    ]

    # c#1 moved into Build 2 h before its merge, c#2 4 h, c#3 1 h; c#4 has no start and no lead time.
    starts = %{"c#1" => at(8), "c#2" => at(7), "c#3" => at(11)}

    stops = [
      ci_stop("c#1", at(9), 10),
      ci_stop("c#2", at(9), 20),
      ci_stop("c#2", at(10), 30),
      # A red CI is no wait on CI.
      ci_stop("c#3", at(10), 40, "ci-failed"),
      ci_stop("c#4", at(12), 5)
    ]

    # One Delay of yesterday does not count.
    delays = [at(10, 15), at(14), DateTime.add(@from, -60)]
    owner_messages = for minute <- 1..6, do: at(9, minute)
    # 10 page loads of 0.1 s to 1.0 s at 9 AM, and one of yesterday that does not count.
    page_loads = [{DateTime.add(@from, -3600), 9.0} | for(k <- 1..10, do: {at(9), k / 10})]

    values =
      values(
        inputs(%{
          merges: merges,
          starts: starts,
          stops: stops,
          delays: delays,
          owner_messages: owner_messages,
          page_loads: page_loads
        })
      )

    # Hand count. 4 Cards in 24 hours.
    assert values["cards_merged"] == 0.17
    # Lead times 1, 2 and 4 h: the median is 2 h.
    assert values["lead_time"] == 7200
    # CI waits 0, 5, 10 and 50 minutes: the 90th percentile of 4 is the 4th.
    assert values["ci_wait"] == 3000
    # Page loads of 0.1 s to 1.0 s: the 90th percentile of 10 is the 9th.
    assert values["page_load"] == 0.9
    assert values["delays"] == 2
    assert values["change_failure_rate"] == 0.25
    assert values["owner_messages_per_card"] == 1.5
  end

  test "each measure names its goal and the Owner's target, in the order of the tray" do
    assert for(m <- Measures.compute(inputs(%{})), do: {m.name, m.goal, m.target}) == [
             {"cards_merged", "Speed", 2},
             {"lead_time", "Speed", 12_600},
             {"ci_wait", "Speed", 1200},
             {"page_load", "Speed", 2},
             {"delays", "Reliability", 0},
             {"change_failure_rate", "Reliability", 0.15},
             {"owner_messages_per_card", "Reliability", 1}
           ]
  end

  # The Rule "A measure with no data is not measured, never zero" (conductor#581, conductor#611).
  test "a measure with no data is not measured, never zero; a count of nothing is 0" do
    values = values(inputs(%{owner_messages: :not_measured}))

    assert values["lead_time"] == :not_measured
    assert values["ci_wait"] == :not_measured
    assert values["page_load"] == :not_measured
    assert values["change_failure_rate"] == :not_measured
    assert values["owner_messages_per_card"] == :not_measured
    assert values["cards_merged"] == 0.0
    assert values["delays"] == 0

    # A merged Card with no start has no lead time; a chat log that was not read has no messages per Card.
    values = values(inputs(%{merges: [merge("c#1", at(9))], owner_messages: :not_measured}))
    assert values["lead_time"] == :not_measured
    assert values["owner_messages_per_card"] == :not_measured
    assert values["ci_wait"] == 0

    # A store of page loads that did not answer, and a period with page loads of another day only.
    assert values(inputs(%{page_loads: :not_measured}))["page_load"] == :not_measured

    assert values(inputs(%{page_loads: [{DateTime.add(@from, -60), 1.0}]}))["page_load"] ==
             :not_measured
  end

  test "the hours of a period start at its start and end at the hour of now, each with its hour on the Owner's clock" do
    hours = Measures.hourly(inputs(%{}), at(10, 30))
    assert Enum.map(hours, & &1.at) == for(hour <- 0..10, do: at(hour))
    assert Enum.map(hours, & &1.hour) == Enum.to_list(0..10)
    assert [%{at: @from, hour: 0}] = Measures.hourly(inputs(%{}), @from)
  end

  # The Rule "The tray charts the last 24 hours, and Merged today counts from the Owner's midnight" (conductor#619).
  describe "the tray's window" do
    test "is the last 24 hours, the hour of now the 24th, at any hour" do
      for now <- [at(1, 15), at(0, 0), at(23, 59), at(13, 5)] do
        window = Measures.today(now)
        hours = Measures.hourly(Map.merge(inputs(%{}), window), now)

        assert length(hours) == 24
        assert List.last(hours).at == %{now | minute: 0}
        assert window.to == now
      end
    end

    test "counts the merges of the last 24 hours in each rate measure, and none before" do
      now = at(1, 15)
      # 25 hours ago, then yesterday evening, then after midnight.
      merges = [
        merge("c#0", at(0, 15) |> DateTime.add(-24 * 3600)),
        merge("c#1", at(-4)),
        merge("c#2", at(0, 40))
      ]

      starts = %{"c#0" => at(-30), "c#1" => at(-6), "c#2" => at(0)}
      inputs = Map.merge(inputs(%{merges: merges, starts: starts}), Measures.today(now))

      newest = inputs |> Measures.hourly(now) |> List.last()
      # The lead times of c#1, 2 h, and of c#2, 40 min: the median of the two, not of c#2 alone.
      assert value(newest.measures, "lead_time") == div(7200 + 2400, 2)
      # c#0 left the window: no hour counts it.
      assert inputs
             |> Measures.hourly(now)
             |> Enum.map(&value(&1.measures, "cards_merged"))
             |> Enum.sum() == 2
    end

    test "gives Merged today only the hours from the Owner's midnight" do
      now = at(1, 15)

      merges =
        for {card, hour} <- [{"c#1", -6}, {"c#2", -5}, {"c#3", -1}, {"c#4", 0}],
            do: merge(card, at(hour, 40))

      hours = Measures.hourly(Map.merge(inputs(%{merges: merges}), Measures.today(now)), now)

      assert ConductorWeb.ProgressMeasures.merged_today(%{hours: hours}) == 1
    end
  end

  property "each hour's point of the four others equals compute/1 of the inputs to that hour's end" do
    check all(inputs <- day(), now <- minute()) do
      for point <- Measures.hourly(inputs, now) do
        since = Measures.compute(%{inputs | to: DateTime.add(point.at, 3600)})

        for name <- ~w(lead_time ci_wait change_failure_rate owner_messages_per_card),
            do: assert(value(point.measures, name) == value(since, name))
      end
    end
  end

  property "each hour's count covers only that hour" do
    check all(inputs <- day(), now <- minute()) do
      for point <- Measures.hourly(inputs, now) do
        ends = DateTime.add(point.at, 3600)
        in_hour? = &(DateTime.compare(&1, point.at) != :lt and DateTime.compare(&1, ends) == :lt)

        merged =
          for merge <- inputs.merges, in_hour?.(merge.merged_at), uniq: true, do: merge.card

        assert value(point.measures, "cards_merged") == length(merged)
        assert value(point.measures, "delays") == Enum.count(inputs.delays, in_hour?)

        # The page loads of the hour only: none gives not measured, never 0 (conductor#611).
        loads = for {at, seconds} <- inputs.page_loads, in_hour?.(at), do: seconds
        assert value(point.measures, "page_load") == p90(loads)
      end
    end
  end

  defp value(measures, name), do: Enum.find(measures, &(&1.name == name)).value

  # The 90th percentile of `seconds` by a hand count: the value that 90% of the values do not pass.
  defp p90([]), do: :not_measured

  defp p90(seconds) do
    sorted = Enum.sort(seconds)
    Float.round(Enum.at(sorted, ceil(length(sorted) * 9 / 10) - 1) * 1.0, 2)
  end

  defp minute, do: map(integer(0..(24 * 60 - 1)), &at(0, &1))

  # A day of merges, starts, CI waits, Delays and Owner lines, at any minute, and page loads, at any hour.
  defp day do
    gen(
      all(
        {merges, starts, stops} <- tuple({list_of(merge()), starts(), list_of(wait())}),
        {delays, messages} <- tuple({list_of(minute()), messages()}),
        page_loads <- page_loads()
      ),
      do: %{day(merges, starts, stops, delays, messages) | page_loads: page_loads}
    )
  end

  # Page loads of 0 to 30 s, each at the start of an hour of today, as the store of page loads gives the time of a load.
  defp page_loads, do: list_of(tuple({map(integer(0..23), &at/1), float(min: 0.0, max: 30.0)}))

  defp starts, do: map(list_of(tuple({card(), minute()})), &Map.new/1)
  defp messages, do: one_of([constant(:not_measured), list_of(minute())])

  defp day(merges, starts, stops, delays, messages),
    do:
      inputs(%{
        merges: merges,
        starts: starts,
        stops: stops,
        delays: delays,
        owner_messages: messages
      })

  defp card, do: map(integer(1..6), &"c##{&1}")

  defp merge do
    gen(all(card <- card(), at <- minute(), ci <- member_of(["success", "failure", nil])),
      do: merge(card, at, ci)
    )
  end

  defp wait do
    gen(all(card <- card(), at <- minute(), minutes <- integer(0..90)),
      do: ci_stop(card, at, minutes)
    )
  end
end
