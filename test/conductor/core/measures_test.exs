defmodule Conductor.Core.MeasuresTest do
  # dendral/conductor#94, conductor#581, conductor#611, conductor#671, conductor#596: each of the ten measures has the value that a
  # hand count of the same data gives, a measure with no data is not measured, never zero, and each hour of today is the
  # measures of its hour.
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Conductor.Core.Measures

  doctest Measures

  # Thu 2026-12-17, the Owner's midnight.
  @from ~U[2026-12-17 05:00:00Z]

  # The time `hour`:`minute` from the Owner's midnight; a negative hour is the day before.
  defp at(hour, minute \\ 0), do: DateTime.add(@from, hour * 3600 + minute * 60)

  defp merge(card, merged_at, ci \\ "success", jobs \\ %{}),
    do: %{card: card, merged_at: merged_at, commit: "merge-of-#{card}", ci: ci, jobs: jobs}

  defp ci_stop(card, began_at, minutes, cause \\ "ci-running"),
    do: %{
      card: card,
      cause: cause,
      text: nil,
      began_at: began_at,
      ended_at: DateTime.add(began_at, minutes * 60)
    }

  defp waited(card, began_at, minutes), do: ci_stop(card, began_at, minutes, "engineer-waiting")

  defp delay(delayed_at, cause \\ "owner-decision", text \\ nil),
    do: %{cause: cause, text: text, delayed_at: delayed_at}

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
          failed_deploys: [],
          owner_messages: [],
          page_loads: [],
          texts: []
        },
        fields
      )

  defp values(inputs), do: inputs |> Measures.compute() |> Map.new(&{&1.name, &1.value})

  # A recorded day: 4 merges, one with a red master; the starts of 3 Engineers; the waits and CI
  # rounds of the Cards; 2 Delays; 6 Owner lines.
  test "each measure of a recorded day has the value of a hand count" do
    merges = [
      merge("c#1", at(10)),
      merge("c#2", at(11), "failure"),
      merge("c#3", at(12)),
      # A merge commit whose CI still runs is not red.
      merge("c#4", at(13), "pending")
    ]

    # The Engineer of c#1 started 2 h before its merge, of c#2 4 h, of c#3 1 h; c#4 has no start and no time to merge.
    starts = %{"c#1" => at(8), "c#2" => at(7), "c#3" => at(11)}

    stops = [
      ci_stop("c#1", at(9), 10),
      ci_stop("c#2", at(9), 20),
      ci_stop("c#2", at(10), 30),
      # A red CI is no wait on CI.
      ci_stop("c#3", at(10), 40, "ci-failed"),
      ci_stop("c#4", at(12), 5),
      # c#1 waited 30 minutes for its Engineer, and c#2 60. c#3 waited 0, and c#4 has no data.
      waited("c#1", at(7, 30), 30),
      waited("c#2", at(6), 60)
    ]

    # One Delay of yesterday does not count.
    delays = [delay(at(10, 15)), delay(at(14)), delay(DateTime.add(@from, -60))]
    owner_messages = for minute <- 1..6, do: at(9, minute)
    # 10 page loads of 0.1 s to 1.0 s at 9 AM, and one of yesterday that does not count.
    # 120 sentences with 3 breaks, 80 with 5, and a text of yesterday that does not count.
    texts = [{at(9), 120, 3}, {at(13), 80, 5}, {DateTime.add(@from, -60), 100, 50}]
    page_loads = [{DateTime.add(@from, -3600), 9.0} | for(k <- 1..10, do: {at(9), k / 10})]

    values =
      values(
        inputs(%{
          merges: merges,
          starts: starts,
          stops: stops,
          delays: delays,
          owner_messages: owner_messages,
          page_loads: page_loads,
          texts: texts
        })
      )

    # Hand count. 4 Cards in 24 hours.
    assert values["cards_merged"] == 0.17
    # Waits of 0, 30 and 60 minutes: the median is 30 minutes.
    assert values["queue_wait"] == 1800
    # Times to merge of 1, 2 and 4 h: the median is 2 h.
    assert values["build_to_merge"] == 7200
    # 4 CI rounds of 4 Cards, of 5, 10, 20 and 30 minutes: the 90th percentile of 4 is the 4th.
    assert values["ci_rounds"] == 1.0
    assert values["ci_round_minutes"] == 30.0
    # Page loads of 0.1 s to 1.0 s: the 90th percentile of 10 is the 9th.
    assert values["page_load"] == 0.9
    assert values["delays"] == 2
    assert values["change_failure_rate"] == 0.25
    assert values["owner_messages_per_card"] == 1.5
    # 8 breaks in 200 sentences.
    assert values["rule_breaks_per_100"] == 4.0
  end

  test "each measure names its goal and the Owner's target, in the order of the tray" do
    assert for(m <- Measures.compute(inputs(%{})), do: {m.name, m.goal, m.target}) == [
             {"cards_merged", "Speed", 2},
             {"queue_wait", "Speed", 3600},
             {"build_to_merge", "Speed", 9000},
             {"ci_rounds", "Speed", 3},
             {"ci_round_minutes", "Speed", 7},
             {"page_load", "Speed", 2},
             {"delays", "Reliability", 0},
             {"change_failure_rate", "Reliability", 0.15},
             {"owner_messages_per_card", "Reliability", 1},
             {"rule_breaks_per_100", "Reliability", 2}
           ]
  end

  # The Rule "A measure with no data is not measured, never zero" (conductor#581, conductor#611,
  # conductor#671).
  test "a measure with no data is not measured, never zero; a count of nothing is 0" do
    values = values(inputs(%{owner_messages: :not_measured}))

    for name <- ~w(queue_wait build_to_merge ci_rounds ci_round_minutes),
        do: assert(values[name] == :not_measured, name)

    assert values["page_load"] == :not_measured
    assert values["change_failure_rate"] == :not_measured
    assert values["owner_messages_per_card"] == :not_measured
    assert values["cards_merged"] == 0.0
    assert values["delays"] == 0

    # A merged Card with no start and no Stop has no wait and no time to merge, and no CI round
    # has no minutes; a chat log that was not read has no messages per Card.
    values = values(inputs(%{merges: [merge("c#1", at(9))], owner_messages: :not_measured}))
    assert values["queue_wait"] == :not_measured
    assert values["build_to_merge"] == :not_measured
    assert values["ci_round_minutes"] == :not_measured
    assert values["owner_messages_per_card"] == :not_measured

    # A Card is there to count, so its CI rounds are a count of nothing, and its change did not fail.
    assert values["ci_rounds"] == 0.0
    assert values["change_failure_rate"] == 0.0

    # A store of page loads that did not answer, and a period with page loads of another day only.
    assert values(inputs(%{page_loads: :not_measured}))["page_load"] == :not_measured

    assert values(inputs(%{page_loads: [{DateTime.add(@from, -60), 1.0}]}))["page_load"] ==
             :not_measured
  end

  # The same Rule for the rule breaks per 100 sentences (conductor#596).
  test "a period with no sentence, or with texts not read, has no rule breaks per 100 sentences, never zero" do
    breaks = &values(inputs(%{texts: &1}))["rule_breaks_per_100"]

    assert breaks.([]) == :not_measured
    assert breaks.(:not_measured) == :not_measured
    # A text of code only has no sentence.
    assert breaks.([{at(9), 0, 0}]) == :not_measured
    assert breaks.([{DateTime.add(@from, -60), 10, 1}, {at(24), 10, 1}]) == :not_measured
    # Sentences with no break are a count of nothing.
    assert breaks.([{at(9), 10, 0}]) == 0.0
  end

  # conductor#671: the CI wait of a Card is its rounds times the minutes of each one.
  describe "the CI rounds" do
    test "Many: 5 rounds of 4 minutes give 5 rounds per Card and 4 minutes per round" do
      stops = for n <- 1..5, do: ci_stop("c#1", at(8, 10 * n), 4)
      values = values(inputs(%{merges: [merge("c#1", at(9, 30))], stops: stops}))
      assert values["ci_rounds"] == 5.0
      assert values["ci_round_minutes"] == 4.0
    end

    test "Boundaries: a Stop past No CI started after is no round, and a Card that did not merge counts in none" do
      no_ci = %{
        ci_stop("c#1", at(8), 300)
        | text: "No CI started on commit abc in time: these required checks have no status: test."
      }

      stops = [no_ci, ci_stop("c#1", at(7), 6), ci_stop("c#2", at(7), 50)]
      values = values(inputs(%{merges: [merge("c#1", at(14))], stops: stops}))
      assert values["ci_rounds"] == 1.0
      assert values["ci_round_minutes"] == 6.0
    end
  end

  # conductor#671: the lead time of a Card is its wait for an Engineer and the work.
  describe "the wait for an Engineer and the work" do
    test "One: a Card that waited 3 hours, and whose Engineer worked 2 hours" do
      inputs = %{
        merges: [merge("c#1", at(9))],
        starts: %{"c#1" => at(7)},
        stops: [waited("c#1", at(4), 180)]
      }

      values = values(inputs(inputs))
      assert values["queue_wait"] == 3 * 3600
      assert values["build_to_merge"] == 2 * 3600
    end

    test "Many: a second wait in the Build queue, after the Engineer ended, is no work" do
      inputs = %{
        merges: [merge("c#1", at(9))],
        starts: %{"c#1" => at(5)},
        stops: [waited("c#1", at(4), 60), waited("c#1", at(6), 30)]
      }

      values = values(inputs(inputs))
      assert values["queue_wait"] == 90 * 60
      assert values["build_to_merge"] == 4 * 3600 - 30 * 60
    end
  end

  # conductor#671: only a Delay that the Owner ends counts (`Conductor.Core.Stops.ender/1`, conductor#650).
  test "the Delays are those of the Owner, and of no other ender" do
    counted = fn delays -> values(inputs(%{delays: delays}))["delays"] end

    assert counted.([delay(at(9), "owner-decision")]) == 1

    others = [
      delay(at(9), "ci-running"),
      delay(at(9), "ci-running", "No CI started on commit abc in time."),
      delay(at(9), "ci-failed"),
      delay(at(9), "tech-lead-decision"),
      delay(at(9), "logged-out"),
      delay(at(9), "blocked", "Waits on c#2 \"B\", in Build for 1 day."),
      delay(at(9), "blocked", "Waits on c#2 \"B\", in Draft for 1 day: it waits on the Owner."),
      delay(at(9), "blocked", "Waits on c#2 \"B\", in no column of the Board."),
      delay(at(9), "conductor-error")
    ]

    for other <- others, do: assert(counted.([other]) == 0, inspect(other))
    assert counted.([delay(at(9)) | others]) == 1
  end

  describe "the change failure rate" do
    defp rate(merges, failed_deploys \\ []),
      do: values(inputs(%{merges: merges, failed_deploys: failed_deploys}))["change_failure_rate"]

    test "One: a failed Deploy or a RollBack fails the merge of its commit, and no other merge" do
      merges = for n <- 1..4, do: merge("c##{n}", at(n))
      assert rate(merges, ["merge-of-c#2"]) == 0.25
      assert rate(merges, ["a-commit-of-no-merge"]) == 0.0
      # A merge whose commit Gitea did not name has no Deploy to match.
      assert rate([%{merge("c#1", at(1)) | commit: nil}], ["merge-of-c#1"]) == 0.0
    end

    test "Many: a red nightly run fails each merge since the run before it" do
      merges = [
        merge("c#1", at(1)),
        merge("c#2", at(2), "success", %{"laws" => :passed}),
        merge("c#3", at(3)),
        merge("c#4", at(4), "failure", %{"laws" => :failed}),
        merge("c#5", at(5))
      ]

      # c#3 and c#4 failed. The good run on c#2 covers c#1 and c#2, and no run tested c#5 yet.
      assert rate(merges) == 0.4
      # The order of the read does not count.
      assert rate(Enum.reverse(merges)) == 0.4
    end

    test "Interfaces: each job of master has its own next result, and a repo reads only its own master" do
      merges = [
        merge("c#1", at(1)),
        # The good result of one job does not hide the later red result of another job.
        merge("c#2", at(2), "success", %{"publish" => :passed}),
        merge("c#3", at(3), "failure", %{"laws" => :failed}),
        merge("d#1", at(1)),
        merge("d#2", at(2))
      ]

      assert rate(merges) == 0.6
    end

    # The Card's Success Criteria: each failed merge counts once, and a merge with two failures counts once.
    property "is the share of the merges with a failed Deploy, a red merge commit or a red next run, each once" do
      check all(
              kinds <-
                list_of(
                  {boolean(), member_of(["success", "failure", "error", "pending", nil]),
                   member_of([:none, :passed, :failed])},
                  min_length: 1,
                  max_length: 20
                )
            ) do
        merges =
          for {{_deploy, ci, night}, n} <- Enum.with_index(kinds, 1),
              do:
                merge("c##{n}", at(0, n), ci, if(night == :none, do: %{}, else: %{"n" => night}))

        failed_deploys =
          for {{true, _ci, _night}, n} <- Enum.with_index(kinds, 1), do: "merge-of-c##{n}"

        # The hand count of each merge: its own results, or the first night at or after it.
        next = fn n ->
          kinds |> Enum.drop(n) |> Enum.map(&elem(&1, 2)) |> Enum.find(&(&1 != :none))
        end

        failed =
          for {{deploy, ci, _night}, n} <- Enum.with_index(kinds),
              deploy or ci in ["failure", "error"] or next.(n) == :failed,
              do: n

        assert rate(merges, failed_deploys) == Float.round(length(failed) / length(kinds), 2)
      end
    end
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

      # The times to merge of c#1, 2 h, and of c#2, 40 min: the median of the two, not of c#2 alone.
      assert value(newest.measures, "build_to_merge") == div(7200 + 2400, 2)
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

  property "each hour's point of the others equals compute/1 of the inputs to that hour's end" do
    check all(inputs <- day(), now <- minute()) do
      for point <- Measures.hourly(inputs, now) do
        since = Measures.compute(%{inputs | to: DateTime.add(point.at, 3600)})

        for name <-
              ~w(queue_wait build_to_merge ci_rounds ci_round_minutes change_failure_rate owner_messages_per_card) ++
                ["rule_breaks_per_100"],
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

        assert value(point.measures, "delays") ==
                 Enum.count(inputs.delays, &in_hour?.(&1.delayed_at))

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

  # A day of merges, starts, CI rounds and waits, Delays and Owner lines, at any minute, and page loads, at any hour.
  defp day do
    gen(
      all(
        {merges, starts, stops} <- tuple({list_of(merge()), starts(), list_of(wait())}),
        {delays, messages} <- tuple({delays(), messages()}),
        page_loads <- page_loads(),
        texts <- texts()
      ),
      do: %{
        day(merges, starts, stops, delays, messages)
        | page_loads: page_loads,
          texts: texts
      }
    )
  end

  # Page loads of 0 to 30 s, each at the start of an hour of today, as the store of page loads gives the time of a load.
  defp page_loads, do: list_of(tuple({map(integer(0..23), &at/1), float(min: 0.0, max: 30.0)}))

  defp texts, do: list_of(tuple({minute(), integer(0..50), integer(0..5)}))

  defp starts, do: map(list_of(tuple({card(), minute()})), &Map.new/1)
  defp delays, do: list_of(map(minute(), &delay/1))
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
    gen(
      all(
        card <- card(),
        at <- minute(),
        ci <- member_of(["success", "failure", nil]),
        jobs <- member_of([%{}, %{"laws" => :passed}, %{"laws" => :failed}])
      ),
      do: merge(card, at, ci, jobs)
    )
  end

  defp wait do
    gen(
      all(
        card <- card(),
        at <- minute(),
        minutes <- integer(0..90),
        cause <- member_of(["ci-running", "engineer-waiting"])
      ),
      do: ci_stop(card, at, minutes, cause)
    )
  end
end
