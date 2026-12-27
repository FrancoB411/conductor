defmodule Conductor.Features.Conductor94Test do
  # dendral/conductor#94: the TechLead reads the Punch list of Stops through the API, Conductor sets the merge time
  # budget from its own merge history, and Conductor computes its Performance measures each day and each week. Since
  # conductor#581 the week's scenarios count the six measures of that Card.
  # The steps give recorded data to Conductor: rows of the `stops` and `actions` tables, as the StateKeeper writes them,
  # the merges and master's statuses on the test GitHost, and the Owner's lines of the TechLead chat log on the test
  # Engineer. Then the real Measures Sensor runs at a fixed time, and each Then step reads the API with the TechLead
  # token, as conductor#97 does. Since conductor#537 the merge budget scenarios put their merges on the Gitea twin, with
  # the times that Gitea stamps. They drive one Card through the real Gitea Adapter and the Clock.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper, the test GitHost and the test Engineer are named processes.
  use Cabbage.Feature, async: false, file: "conductor-94.feature"

  import Conductor.Test.APIRequests, only: [as: 3]
  import Phoenix.ConnTest

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.Adapters.GitHost.MarkerSignature
  alias Conductor.BoardActions
  alias Conductor.FakeAISession
  alias Conductor.Inputs.API.Tools
  alias Conductor.Inputs.MeasuresPass
  alias Conductor.Inputs.Sensors
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.CommandJobs
  alias Conductor.Runtime.StateKeeper.Stops
  alias Conductor.Runtime.Storage.Action
  alias Conductor.Runtime.Storage.Repo
  alias Conductor.Runtime.Storage.Stop
  alias Conductor.Scope
  alias Conductor.StateKeeperReads
  alias Conductor.Test.CardText
  alias Conductor.Test.LinuxUserHeader
  alias Conductor.Tokens

  @endpoint ConductorWeb.Endpoint

  # The ISO week 2026-W49: Monday 2026-11-30 to Monday 2026-12-07, in the Owner's time zone (conductor#417): each
  # day starts at midnight EST, 05:00 UTC.
  @week "2026-W49"
  @monday ~U[2026-11-30 05:00:00Z]
  # The first Clock Fact of the next week, 1:00 AM EST: the Measures Sensor saves the week before.
  @next_week ~U[2026-12-07 06:00:00Z]

  # Tue 2026-12-01, 00:13 AM EST, for the merge budget.
  @t0 ~U[2026-12-01 05:13:00Z]

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    {:ok, %{card: card}} = BoardActions.start_board()
    %{card: card, conn: build_conn()}
  end

  # Scenario: Conductor computes the ten measures for a week

  defgiven ~r/^a week with 3 merged Cards, one with a red master, and one Delay\z/, _, _context do
    [a, b, c] = cards(3)

    # Card A: in Build Mon 10:00, merged Mon 12:10. Card B: Tue 09:00 to Tue 13:05. Card C: Wed 10:00 to Wed 10:35, and
    # master turned red on its merge commit.
    merged(a, at(0, 10, 0), at(0, 12, 10), "success")
    merged(b, at(1, 9, 0), at(1, 13, 5), "success")
    merged(c, at(2, 10, 0), at(2, 10, 35), "failure")

    # CI ran 10 minutes for A and 30 for B; C waited on no CI.
    stop(a, "ci-running", at(0, 11, 0), at(0, 11, 10), "engineer")
    stop(b, "ci-running", at(1, 12, 0), at(1, 12, 30), "engineer")

    # An owner-decision Stop of Card B became a Delay on Tuesday.
    Repo.insert!(%Stop{
      card: b,
      cause: "owner-decision",
      began_at: at(1, 10, 0),
      ended_at: at(1, 10, 40),
      ended_by: "owner",
      delayed_at: at(1, 10, 30)
    })

    {:ok, %{cards: [a, b, c]}}
  end

  defwhen ~r/^the week's measures run\z/, _, _context do
    MeasuresPass.run(@next_week)
    :ok
  end

  defthen ~r/^Conductor saves the Cards merged per hour, wait for an Engineer, Build to merge, CI rounds per Card, minutes per CI round, Delays, change failure rate, Owner messages per Card and page load for that week\z/,
          _,
          %{conn: conn} do
    measures = measures(conn, @week)

    # Hand count. 3 Cards in the 168 hours of the week.
    assert measures["cards_merged"]["value"] == 0.02
    # Build to merge: A 2 h 10 min, B 4 h 5 min, C 35 min; the median is A.
    assert measures["build_to_merge"]["value"] == 7800
    # Each Engineer started with no wait in the Build queue.
    assert measures["queue_wait"]["value"] == 0
    # 2 CI rounds of 3 Cards, of 10 and 30 minutes: the 90th percentile of 2 is the 2nd.
    assert measures["ci_rounds"]["value"] == 0.67
    assert measures["ci_round_minutes"]["value"] == 30.0
    assert measures["delays"]["value"] == 1
    # Master turned red after 1 of 3 merges.
    assert measures["change_failure_rate"]["value"] == 0.33
    # The Owner typed no line in the week.
    assert measures["owner_messages_per_card"]["value"] == 0.0
    # The week holds no page load: the handler keeps today only.
    assert Map.has_key?(measures, "page_load")
    {:ok, %{measures: measures}}
  end

  defthen ~r/^each measure names its goal, Speed or Reliability\z/, _, %{measures: measures} do
    # The measures of conductor#581, the page load of conductor#611, the split measures of conductor#671,
    # and the rule breaks of conductor#596.
    assert map_size(measures) == 10

    for {_name, measure} <- measures,
        do: assert(measure["goal"] in ["Speed", "Reliability"])

    assert measures["build_to_merge"]["goal"] == "Speed"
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

  # Scenario: A measure with no data is not measured

  defgiven ~r/^no Card merged on a day\z/, _, _context do
    # Sunday 2026-12-06, the day that @next_week saves: the test GitHost holds no merge.
    assert {:ok, []} = Fake.merged_since("2026-12-06T05:00:00Z")
    :ok
  end

  defwhen ~r/^the day's measures run\z/, _, _context do
    MeasuresPass.run(@next_week)
    :ok
  end

  defthen ~r/^Build to merge shows "not measured", not zero\z/, _, %{conn: conn} do
    measures = measures(conn, "2026-12-06")
    assert measures["build_to_merge"]["value"] == "not measured"
    # A count of no merge is a count.
    assert measures["cards_merged"]["value"] == 0.0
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
          _context do
    card = green_in_review(twin_card())
    StopsPass.run(DateTime.add(@t0, String.to_integer(minutes) * 60))
    {:ok, %{card: card}}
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
           _context do
    on_twin()
    card = twin_card()
    Twin.label(card, "change/irreversible")
    # It waits on the Owner's grant of its merge in Build, before MasterCurrent (conductor#652).
    {:ok, %{card: green_in_review(card, :build)}}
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

  # Scenario: Conductor counts Owner messages per merged Card

  defgiven ~r/^a week with 4 merged Cards and 8 Owner messages about them\z/, _, _context do
    [a, b, c, d] = cards(4)

    for {card, day} <- Enum.with_index([a, b, c, d]),
        do: merged(card, at(day, 9, 0), at(day, 15, 0), "success")

    # 8 lines that the Owner typed in the TechLead chat log during the week, and one of the week before. A prompt of
    # Conductor in the week is no line of the Owner (conductor#524).
    lines =
      for n <- 1..8, do: %{at: DateTime.to_unix(at(rem(n, 5), 11, n)), text: "Owner line #{n}"}

    last_week = %{at: DateTime.to_unix(DateTime.add(@monday, -3600)), text: "Last week"}
    to_do = %{at: DateTime.to_unix(at(1, 12, 0)), text: "TODO LIST <!-- from=conductor -->"}
    FakeAISession.set_prompts([last_week, to_do | lines])
    :ok
  end

  defthen ~r/^Owner messages per Card is 2, with the goal under 1\z/, _, %{conn: conn} do
    measures = measures(conn, @week)

    assert Map.take(measures["owner_messages_per_card"], ["value", "target"]) == %{
             "value" => 2.0,
             "target" => 1.0
           }

    {:ok, %{measures: measures}}
  end

  defthen ~r/^the API Query of the week returns these numbers, and no person typed a value\z/,
          _,
          %{conn: conn} do
    # The Query with no period gives the newest week: the same numbers.
    reply = json_response(get(tech_lead(conn), "/api/queries/measures"), 200)
    assert reply["period"] == @week
    by_name = Map.new(reply["measures"], &{&1["name"], &1})
    assert by_name["owner_messages_per_card"]["value"] == 2.0
    assert by_name["cards_merged"]["value"] == 0.02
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

  # Conductor started the Engineer of the Card at `build_at`, as the Action log records it, and Gitea merged its pull
  # request at `merged_at`; master's statuses on its merge commit give `ci`.
  defp merged(card, build_at, merged_at, ci) do
    Repo.insert!(%Action{
      card: card,
      command: "start_engineer",
      reason: "the Card is in Build",
      result: "done",
      at: build_at
    })

    Fake.put_merge(card, merged_at, "merge-of-#{card}", ci)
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

  # Merges of reversible pull requests on the Gitea twin, one each hour before @t0 (conductor#537). Each wait in
  # seconds from the green CI to the merge gives one merge. Then the Measures Sensor reads them at @t0.
  defp history(waits) do
    on_twin()

    for {wait, n} <- Enum.with_index(waits) do
      merged = DateTime.add(@t0, -(n + 1) * 3600)
      card = Twin.add_card()
      Twin.open_pull_request(card, "merged-#{n}")
      Twin.ci(card, "success", DateTime.add(merged, -wait))
      Twin.owner_merges(card, merged)
    end

    MeasuresPass.run(@t0)
  end

  # The steps of the merge budget read the Gitea twin through the real Gitea Adapter (conductor#537).
  defp on_twin do
    Twin.new_org()
    BoardActions.use_git_host(Gitea)
  end

  defp twin_card do
    card = Twin.add_card()
    Twin.write_card(card, CardText.valid())
    card
  end

  # The Card goes into Review with green CI at @t0, and the Clock Fact at @t0 reads it, as conductor#53 does. Gitea
  # stamps the green CI at @t0.
  # The marker of a passed code review of commit-1, as Conductor writes it on the Card (conductor#165).
  @passed "<!-- code-review commit=commit-1 inputs=v1:x round=1 blocking= verdict=pass -->"

  defp green_in_review(card, stage \\ :review) do
    Twin.move(card, "Build")
    Twin.open_pull_request(card, "commit-1", ["lib/report.ex"])
    Twin.ci(card, "success", @t0)
    # A Card in Review passed the code review of its newest commit, in Build (conductor#630).
    :ok = Gitea.add_comment(card, MarkerSignature.sign(card, "A saved review.\n\n#{@passed}"))
    Twin.move(card, "Review")
    :ok = Sensors.GitHost.read(card)
    :ok = BoardActions.read_column(card)

    # The review passed, so the walk queues the merge at once (conductor#630). Nobody merges the pull request in this
    # scenario, so the test cancels the merge before ObanUniqueJob runs it.
    CommandJobs.cancel(card, "merge_pull_request")
    Oban.drain_queue(queue: :default)
    assert StateKeeperReads.stage(card) == stage
    StopsPass.run(@t0)
    card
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
