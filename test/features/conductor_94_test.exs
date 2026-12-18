defmodule Conductor.Features.Conductor94Test do
  # dendral/conductor#94: the TechLead reads the Punch list of Stops through the API, Conductor sets the merge time
  # budget from its own merge history, and Conductor computes its Performance measures each day and each week.
  # The steps give recorded data to Conductor: rows of the `stops` and `merge_times` tables, as the StateKeeper writes
  # them, the timeline of each Card on the test GitHost, and the Owner's lines of the TechLead chat log on the test
  # Engineer. Then the real Measures Sensor runs at a fixed time, and each Then step reads the API with the TechLead
  # token, as conductor#97 does. The merge budget scenarios drive one Card through the test GitHost and the Clock, as
  # conductor#53 does.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper, the test GitHost and the test Engineer are named processes.
  use Cabbage.Feature, async: false, file: "conductor-94.feature"

  import Conductor.BoardActions, only: [drag_into_build: 1, reconcile: 0]
  import Conductor.Test.APIRequests, only: [as: 3]
  import Phoenix.ConnTest

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.BoardActions
  alias Conductor.FakeAISession
  alias Conductor.Inputs.API.Tools
  alias Conductor.Inputs.HookPass
  alias Conductor.Inputs.MeasuresPass
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.StateKeeper.Stops
  alias Conductor.Runtime.Storage.MergeTime
  alias Conductor.Runtime.Storage.Repo
  alias Conductor.Runtime.Storage.Stop
  alias Conductor.Scope
  alias Conductor.StateKeeperReads
  alias Conductor.Test.LinuxUserHeader
  alias Conductor.Tokens

  @endpoint ConductorWeb.Endpoint

  # The ISO week 2026-W49: Monday 2026-11-30 to Monday 2026-12-07, in the Owner's time zone (conductor#417): each
  # day starts at midnight EST, 05:00 UTC.
  @week "2026-W49"
  @monday ~U[2026-11-30 05:00:00Z]
  # The first Clock Fact of the next week, 1:00 AM EST: the Measures Sensor saves the week before.
  @next_week ~U[2026-12-07 06:00:00Z]
  # The Owner's Gitea login in config/test.exs, and the account that merges for Conductor.
  @owner "the-owner"
  @merger "dendral-conductor"

  # Tue 2026-12-01, 00:13 AM EST, for the merge budget.
  @t0 ~U[2026-12-01 05:13:00Z]

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    {:ok, %{card: card}} = BoardActions.start_board()
    %{card: card, conn: build_conn()}
  end

  # Scenario: Conductor computes the six measures for a week

  defgiven ~r/^a week with 3 merged Cards, one revert, and one Stop that the Owner ended after 40 minutes\z/,
           _,
           _context do
    [a, b, c] = cards(3)

    # Card A: in Build Mon 10:00, merged Mon 12:10. Card B: Tue 09:00 to Tue 13:05. Card C reverts Card A: Wed 10:00 to
    # Wed 10:35.
    merged(a, at(0, 10, 0), at(0, 12, 10), "Feature A (#{a})")
    merged(b, at(1, 9, 0), at(1, 13, 5), "Feature B (#{b})")
    merged(c, at(2, 10, 0), at(2, 10, 35), ~s[Revert "Feature A (#{a})" (#{c})])
    # The Owner moved each Card into Build, and Conductor merged each one.
    for card <- [a, b, c], do: Fake.set_history(card, %{moves: [@owner], merged_by: @merger})

    # The Owner answered an owner-decision Stop of Card B after 40 minutes.
    stop(b, "owner-decision", at(1, 10, 0), at(1, 10, 40), "owner")
    {:ok, %{cards: [a, b, c]}}
  end

  defwhen ~r/^the week's measures run\z/, _, _context do
    MeasuresPass.run(@next_week)
    :ok
  end

  defthen ~r/^Conductor saves the lead time, deploy frequency, change failure rate, time to restore and Owner touches per card for that week\z/,
          _,
          %{conn: conn, cards: [_a, b, _c]} do
    measures = measures(conn, @week)

    # Hand count. Lead times: A 2 h 10 min, B 4 h 5 min, C 35 min; the median is A, the slowest B.
    assert measures["lead_time"]["value"] == %{
             "median" => 7800,
             "slowest" => %{"card" => b, "seconds" => 14_700}
           }

    # 3 merges went live in 7 days.
    assert measures["deploy_frequency"]["value"] == 0.43
    # A revert follows Card A: 1 of 3 merges.
    assert measures["change_failure_rate"]["value"] == 0.33
    # One Stop of 40 minutes.
    assert measures["time_to_restore"]["value"] == %{"median" => 2400, "longest" => 2400}
    # 1 Stop that the Owner ended and 3 Owner moves, over 3 merged Cards.
    assert measures["owner_touches_per_card"]["value"] == 1.33
    {:ok, %{measures: measures}}
  end

  defthen ~r/^each measure names its goal, Speed or Reliability\z/, _, %{measures: measures} do
    assert map_size(measures) == 9

    for {_name, measure} <- measures,
        do: assert(measure["goal"] in ["Speed", "Reliability"])

    assert measures["lead_time"]["goal"] == "Speed"
    assert measures["change_failure_rate"]["goal"] == "Reliability"
    :ok
  end

  defthen ~r/^no person typed a value\z/, _, _context do
    # No Command and no Query of the API writes a measure: the Measures Sensor is the one writer.
    names =
      for tool <- Tools.list(Scope.for_account(LinuxUserHeader.owner(), :owner)), do: tool.name

    assert Enum.filter(names, &(&1 =~ "measure")) == ["measures"]

    assert Enum.find(
             Tools.list(Scope.for_account(LinuxUserHeader.owner(), :owner)),
             &(&1.name == "measures")
           ).kind ==
             :query

    :ok
  end

  # Scenario: Tokens per card is not measured before card 117 is built

  defgiven ~r/^no token counts recorded for any Card\z/, _, _context do
    assert Repo.aggregate(Conductor.Runtime.Storage.SessionEnd, :count) == 0
    :ok
  end

  defwhen ~r/^the day's measures run\z/, _, _context do
    MeasuresPass.run(@next_week)
    :ok
  end

  defthen ~r/^tokens per card shows "not measured", not zero\z/, _, %{conn: conn} do
    assert measures(conn, "2026-12-06")["tokens_per_card"]["value"] == "not measured"
    :ok
  end

  # Scenario: The TechLead reads the Punch list of Stops

  defgiven ~r/^3 closed Stops of the Cause ci-failed of 10, 20 and 30 minutes, and one open Stop of the Cause owner-decision that began 50 minutes ago\z/,
           _,
           _context do
    now = ~U[2026-12-03 15:00:00Z]

    # The Clock Fact first: a Clock Fact ends the open Stop of a Card that the StateKeeper does not hold.
    StopsPass.run(now)

    # The StateKeeper holds the Cards of earlier tests, and that Clock Fact may start a Stop of one: the Given holds
    # these four Stops only.
    Repo.delete_all(Stop)
    [x, y, z, w] = cards(4)
    stop(x, "ci-failed", DateTime.add(now, -7200), DateTime.add(now, -6600), "engineer")
    stop(y, "ci-failed", DateTime.add(now, -6000), DateTime.add(now, -4800), "engineer")
    stop(z, "ci-failed", DateTime.add(now, -4000), DateTime.add(now, -2200), "engineer")
    stop(w, "owner-decision", DateTime.add(now, -3000), nil, nil)
    {:ok, %{longest: [z, y, x], open: w}}
  end

  defwhen ~r/^the TechLead runs the Punch list Query through the API\z/, _, %{conn: conn} do
    reply = get(tech_lead(conn), "/api/queries/punch_list")
    {:ok, %{punch_list: json_response(reply, 200)["causes"]}}
  end

  # The Card's Rule ranks each Cause by its total time: 60 minutes before 50 (the Card's comment of 2026-12-07 asks
  # the TechLead about the order that the Story first gave).
  defthen ~r/^owner-decision comes next with 50 minutes and 1 Stop\z/,
          _,
          %{punch_list: [_first, second], open: open} do
    assert second == %{
             "cause" => "owner-decision",
             "seconds" => 3000,
             "stops" => 1,
             "cards" => [%{"card" => open, "seconds" => 3000}]
           }

    :ok
  end

  defthen ~r/^ci-failed comes first with 60 minutes, 3 Stops and its 3 longest Cards\z/,
          _,
          %{punch_list: [first | _rest], longest: [z, y, x]} do
    assert first == %{
             "cause" => "ci-failed",
             "seconds" => 3600,
             "stops" => 3,
             "cards" => [
               %{"card" => z, "seconds" => 1800},
               %{"card" => y, "seconds" => 1200},
               %{"card" => x, "seconds" => 600}
             ]
           }

    :ok
  end

  # Scenario: The merge time budget comes from the merge history

  defgiven ~r/^20 merges of reversible pull requests with green CI, and 90 of each 100 merged within 14 minutes of the green CI\z/,
           _,
           _context do
    # 17 merges after 10 minutes, one after 14 minutes, and 2 after 30 minutes: the 90th percentile is 14 minutes.
    history(List.duplicate(600, 17) ++ [840, 1800, 1800])
  end

  defwhen ~r/^a reversible pull request stays green and unmerged for (?<minutes>\d+) minutes\z/,
          %{minutes: minutes},
          %{card: card} do
    green_in_review(card)
    StopsPass.run(DateTime.add(@t0, String.to_integer(minutes) * 60))
    :ok
  end

  defthen ~r/^a merge-not-run Stop starts at (?<minutes>\d+) minutes\z/,
          %{minutes: minutes},
          %{card: card} do
    assert [%Stop{cause: "merge-not-run", ended_at: nil, began_at: began}] = stops(card)
    assert began == DateTime.add(@t0, String.to_integer(minutes) * 60)
    :ok
  end

  # Scenario: The merge time budget is 10 minutes before 20 merges exist

  defgiven ~r/^19 merges of reversible pull requests with green CI\z/, _, _context do
    # All 19 merged after 2 minutes: with fewer than 20 merges the history does not count.
    history(List.duplicate(120, 19))
  end

  # Scenario: An irreversible pull request with green CI waits on the Owner

  defgiven ~r/^a Card with the label change\/irreversible whose pull request has green CI\z/,
           _,
           %{card: card} do
    Fake.add_label(card, "change/irreversible")
    green_in_review(card)
    :ok
  end

  defwhen ~r/^nobody merges it\z/, _, _context do
    StopsPass.run(DateTime.add(@t0, 11 * 60))
    StopsPass.run(DateTime.add(@t0, 60 * 60))
    :ok
  end

  defthen ~r/^the Cause of its Stop is owner-decision, not merge-not-run\z/,
          _,
          %{card: card, conn: conn} do
    assert [%Stop{cause: "owner-decision", ended_at: nil, began_at: @t0}] = stops(card)

    # The TechLead reads the same Stop through the Card Query of the API.
    reply = json_response(get(tech_lead(conn), "/api/queries/card", %{"card" => card}), 200)
    assert [%{"cause" => "owner-decision", "ended_at" => nil}] = reply["stops"]
    :ok
  end

  # Scenario: Conductor counts Owner messages per merged Card and Owner moves of reversible Cards

  defgiven ~r/^a week with 4 merged reversible Cards, 8 Owner messages about them, 1 Owner move into Build and 0 Owner merges\z/,
           _,
           _context do
    [a, b, c, d] = cards(4)

    for {card, day} <- Enum.with_index([a, b, c, d]),
        do: merged(card, at(day, 9, 0), at(day, 15, 0), "Feature (#{card})")

    # The Owner moved Card A into Build; the TechLead moved the others. Conductor merged each one.
    Fake.set_history(a, %{moves: [@owner], merged_by: @merger})

    for card <- [b, c, d],
        do: Fake.set_history(card, %{moves: ["dendral-tech-lead"], merged_by: @merger})

    # 8 lines that the Owner typed in the TechLead chat log during the week, and one of the week before. A prompt of
    # Conductor in the week is no line of the Owner (conductor#524).
    lines =
      for n <- 1..8, do: %{at: DateTime.to_unix(at(rem(n, 5), 11, n)), text: "Owner line #{n}"}

    last_week = %{at: DateTime.to_unix(DateTime.add(@monday, -3600)), text: "Last week"}
    to_do = %{at: DateTime.to_unix(at(1, 12, 0)), text: "TODO LIST <!-- from=conductor -->"}
    FakeAISession.set_prompts([last_week, to_do | lines])
    :ok
  end

  defthen ~r/^Owner messages per merged card is 2, with the goal about 2\z/, _, %{conn: conn} do
    measures = measures(conn, @week)

    assert Map.take(measures["owner_messages_per_card"], ["value", "target"]) == %{
             "value" => 2.0,
             "target" => 2
           }

    {:ok, %{measures: measures}}
  end

  defthen ~r/^Owner moves of reversible Cards is 1, and Owner merges of reversible Cards is 0, each with the goal 0\z/,
          _,
          %{measures: measures} do
    assert Map.take(measures["owner_moves"], ["value", "target"]) == %{
             "value" => 1,
             "target" => 0
           }

    assert Map.take(measures["owner_merges"], ["value", "target"]) == %{
             "value" => 0,
             "target" => 0
           }

    :ok
  end

  defthen ~r/^the API Query of the week returns these numbers, and no person typed a value\z/,
          _,
          %{conn: conn} do
    # The Query with no period gives the newest week: the same numbers.
    reply = json_response(get(tech_lead(conn), "/api/queries/measures"), 200)
    assert reply["period"] == @week
    by_name = Map.new(reply["measures"], &{&1["name"], &1})
    assert by_name["owner_messages_per_card"]["value"] == 2.0
    assert by_name["owner_moves"]["value"] == 1
    assert by_name["owner_merges"]["value"] == 0
    # The Measures Sensor wrote each row; no tool of the API writes one.
    refute Enum.any?(
             Tools.list(Scope.for_account(LinuxUserHeader.owner(), :owner)),
             &(&1.kind == :command and &1.name =~ "measure")
           )

    :ok
  end

  # The time `hour`:`minute` EST on the day `day` days after Monday of the week.
  defp at(day, hour, minute),
    do: @monday |> DateTime.add(day, :day) |> DateTime.add(hour * 3600 + minute * 60)

  defp cards(n), do: for(_n <- 1..n, do: "conductor##{System.unique_integer([:positive])}")

  # A merge of a reversible pull request, as the StateKeeper records it: the Card went into Build at `build_at`, its CI
  # turned green 5 minutes before `merged_at`, and Conductor merged it at `merged_at`.
  defp merged(card, build_at, merged_at, title) do
    Repo.insert!(%MergeTime{
      card: card,
      title: title,
      reversible: true,
      build_at: build_at,
      green_at: DateTime.add(merged_at, -300),
      merged_at: merged_at
    })
  end

  defp stop(card, cause, began_at, ended_at, ended_by),
    do:
      Repo.insert!(%Stop{
        card: card,
        cause: cause,
        began_at: began_at,
        ended_at: ended_at,
        ended_by: ended_by
      })

  # Merges of reversible pull requests before @t0, one for each wait in seconds from the green CI to the merge.
  defp history(waits) do
    for {wait, n} <- Enum.with_index(waits) do
      green = DateTime.add(@t0, -(n + 1) * 86_400)

      Repo.insert!(%MergeTime{
        card: "conductor##{System.unique_integer([:positive])}",
        reversible: true,
        build_at: DateTime.add(green, -3600),
        green_at: green,
        merged_at: DateTime.add(green, wait)
      })
    end

    :ok
  end

  # The Card goes into Review with green CI, and the first Clock Fact at @t0 sees it green, as conductor#53 does.
  defp green_in_review(card) do
    drag_into_build(card)
    Fake.open_pull_request(card, "commit-1")
    HookPass.send(card, "Stop", DateTime.add(@t0, -60), %{"last_assistant_message" => "PR open."})
    Fake.ci_passed(card)
    reconcile()
    assert StateKeeperReads.stage(card) == :review
    StopsPass.run(@t0)
  end

  defp stops(card) do
    {:ok, stops} = Stops.of_card(card)
    stops
  end

  defp tech_lead(conn), do: as(conn, LinuxUserHeader.conductor(), Tokens.tech_lead())

  # The measures of `period` from the API, by name.
  defp measures(conn, period) do
    reply = json_response(get(tech_lead(conn), "/api/queries/measures?period=#{period}"), 200)
    assert reply["period"] == period
    Map.new(reply["measures"], &{&1["name"], &1})
  end
end
