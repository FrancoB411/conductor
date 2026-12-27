defmodule Conductor.Features.Conductor581Test do
  # dendral/conductor#581: the StateKeeper computes today's six Performance measures by the hour at each read of the
  # Progress page, in the sections Speed and Reliability. Since conductor#671 the lead time and the CI wait are split
  # into their parts, and the Delays are those that wait on the Owner.
  # The steps give Conductor the data it reads: the merges of today and the statuses of their merge commits on the
  # test GitHost, the rows of the `actions` and `stops` tables as the StateKeeper writes them, and the Owner's lines of
  # the TechLead chat log on the test Engineer. Then the real Measures Sensor runs at a fixed time, and the Owner opens
  # the page through the real Endpoint. Each Then step reads the tray by its element ids, and each hour's point through
  # the one Query that the page reads, `Queries.Performance.today/1`.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper, the test GitHost and the test Engineer are named processes.
  use Cabbage.Feature, async: false, file: "conductor-581.feature"

  import Phoenix.ConnTest
  import Phoenix.LiveViewTest
  import ConductorWeb.DisplayLoads, only: [loaded: 1]
  use Conductor.MeasuresWorld

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.BoardActions
  alias Conductor.FakeAISession
  alias Conductor.Inputs.API.Queries.Performance
  alias Conductor.Inputs.MeasuresPass
  alias Conductor.Runtime.Storage.Repo
  alias Conductor.Runtime.Storage.Stop
  alias Conductor.Scope
  alias Conductor.Test.LinuxUserHeader

  @endpoint ConductorWeb.Endpoint

  # Today is Thu 2026-12-17 in the Owner's time zone, America/New_York: it starts at midnight EST, 05:00 UTC.
  @midnight ~U[2026-12-17 05:00:00Z]

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    {:ok, _card} = BoardActions.start_board()
    %{conn: build_conn()}
  end

  # Scenario: The Owner sees the Cards merged in each hour

  defgiven ~r/^Gitea merged the pull requests of Cards A and B between 9:00 and 10:00 today, and of Card C at 10:20\z/,
           _,
           _context do
    [a, b, c] = cards(3)
    merged(a, at(9, 5))
    merged(b, at(9, 50))
    merged(c, at(10, 20))
    :ok
  end

  defwhen ~r/^the Owner opens the Progress page at 10:30\z/, _, %{conn: conn} do
    {:ok, open(conn, at(10, 30))}
  end

  defthen ~r/^"Cards merged per hour" shows 2 at 9 AM and 1 at 10 AM\z/,
          _,
          %{view: view} = context do
    assert point(context, 9, "cards_merged") == 2
    assert point(context, 10, "cards_merged") == 1
    # Each count covers its own hour: no merge before 9 AM.
    assert point(context, 8, "cards_merged") == 0
    # The tray shows the hour of the read, 10 AM.
    assert has_element?(view, "#measure-cards_merged-value", "1")
    :ok
  end

  # Scenario: The time from Build to merge starts at the Engineer's start

  defgiven ~r/^the TechLead moved Card A into Build at 8:00 today, A's Engineer started at 8:30, and Gitea merged A at 9:30\z/,
           _,
           _context do
    [a] = cards(1)
    action(a, "move_into_build", "done", at(8, 0))
    # A start that failed starts no work. A later start of A's Engineer does not move the start.
    action(a, "start_engineer", "failed: no slot", at(8, 10))
    action(a, "start_engineer", "done", at(8, 30))
    action(a, "start_engineer", "done", at(9, 0))
    merged(a, at(9, 30))
    :ok
  end

  defwhen ~r/^the Owner opens the Progress page\z/, _, %{conn: conn} do
    {:ok, open(conn, at(11, 45))}
  end

  defthen ~r/^"Build to merge" at 9 AM shows 1 h\z/, _, %{view: view} = context do
    assert point(context, 9, "build_to_merge") == 3600
    # No Card merged before 9 AM: no time, not 0.
    assert point(context, 8, "build_to_merge") == :not_measured
    # The later hours cover the Cards merged since midnight: the same 1 h.
    assert has_element?(view, "#measure-build_to_merge-value", "1 h")
    :ok
  end

  # Scenario: A Card that the Owner dragged into Build starts at its Engineer's start

  defgiven ~r/^the Owner dragged Card B into Build, so the Action log has no move_into_build entry of B\z/,
           _,
           _context do
    [b] = cards(1)
    {:ok, %{b: b}}
  end

  defgiven ~r/^Conductor started B's Engineer at 8:10, and Gitea merged B at 9:10\z/, _, %{b: b} do
    action(b, "start_engineer", "done", at(8, 10))
    merged(b, at(9, 10))
    :ok
  end

  defthen ~r/^"Build to merge" counts B from 8:10\z/, _, %{view: view} = context do
    assert point(context, 9, "build_to_merge") == 3600
    assert has_element?(view, "#measure-build_to_merge-value", "1 h")
    :ok
  end

  # Scenario: Master goes red after a merge

  defgiven ~r/^Cards A and B merged today, and the merge commit of A on master has a red status\z/,
           _,
           _context do
    [a, b] = cards(2)
    merged(a, at(9, 0), "failure")
    merged(b, at(9, 30), "success")
    :ok
  end

  defwhen ~r/^the Measures Sensor reads today and the Owner opens the Progress page\z/,
          _,
          %{conn: conn} do
    {:ok, open(conn, at(11, 45))}
  end

  defthen ~r/^"Change failure rate" shows 50%, off its goal of under 15%\z/,
          _,
          %{view: view} = context do
    assert point(context, 9, "change_failure_rate") == 0.5
    # The tile shows the value and its unit apart (conductor#582).
    assert has_element?(view, "#measure-change_failure_rate-value", "50")
    assert has_element?(view, "#measure-change_failure_rate-value small", "%")
    # 50% is over 25%: far off goal, red (conductor#582).
    assert has_element?(view, "#measure-change_failure_rate[data-state=error]")
    assert has_element?(view, "#measure-change_failure_rate", "under 15%")
    :ok
  end

  # Scenario: The Owner sees each Delay in its hour

  defgiven ~r/^a Stop of Card D that waits on the Owner passed the time budget of its Cause at 11:15 today\z/,
           _,
           _context do
    [d] = cards(1)

    Repo.insert!(%Stop{
      card: d,
      cause: "owner-decision",
      began_at: at(10, 45),
      delayed_at: at(11, 15)
    })

    :ok
  end

  defthen ~r/^"Delays" shows 1 at 11 AM, off its goal of 0\z/, _, %{view: view} = context do
    assert point(context, 11, "delays") == 1
    # Each count covers its own hour.
    assert point(context, 10, "delays") == 0
    assert has_element?(view, "#measure-delays-value", "1")
    assert has_element?(view, "#measure-delays[data-state=warning]")
    :ok
  end

  # Scenario: The Owner sees the slowest CI rounds

  defgiven ~r/^ten Cards merged today, and their 11 CI rounds took 5 to 50 minutes\z/,
           _,
           _context do
    for {card, n} <- Enum.with_index(cards(10), 1) do
      began = at(8, n)

      # The fourth Card had two rounds: 8 and 12 minutes. A red CI is no CI round.
      if n == 4 do
        stop(card, "ci-running", began, DateTime.add(began, 8 * 60))
        stop(card, "ci-failed", DateTime.add(began, 8 * 60), DateTime.add(began, 30 * 60))
        stop(card, "ci-running", DateTime.add(began, 30 * 60), DateTime.add(began, 42 * 60))
      else
        stop(card, "ci-running", began, DateTime.add(began, n * 5 * 60))
      end

      merged(card, at(10, n))
    end

    :ok
  end

  defthen ~r/^"Minutes per CI round" shows the 90th percentile of the 11 rounds\z/,
          _,
          %{view: view} = context do
    # The rounds are 5, 8, 10, 12, 15, 25, 30, ... 50 minutes: the 10th of the 11, 45 minutes, is the 90th percentile.
    assert point(context, 10, "ci_round_minutes") == 45
    assert has_element?(view, "#measure-ci_round_minutes-value", "45 min")
    # 45 minutes is over 10: far off goal, red (conductor#582).
    assert has_element?(view, "#measure-ci_round_minutes[data-state=error]")
    :ok
  end

  # Scenario: The Owner sees the messages per Card

  defgiven ~r/^the Owner typed 4 lines in the TechLead chat today, and 2 Cards merged today\z/,
           _,
           _context do
    [a, b] = cards(2)
    merged(a, at(9, 0))
    merged(b, at(9, 30))

    # 4 lines of the Owner today, one older than the last 24 hours, and Conductor's to-do list, which is no line of
    # the Owner.
    lines = for n <- 1..4, do: %{at: unix(at(8, n)), text: "Owner line #{n}"}
    yesterday = %{at: unix(DateTime.add(@midnight, -25 * 3600)), text: "Yesterday"}
    to_do = %{at: unix(at(8, 30)), text: "TODO LIST <!-- from=conductor -->"}
    FakeAISession.set_prompts([yesterday, to_do | lines])
    :ok
  end

  defthen ~r/^"Owner messages per Card" shows 2, off its goal of under 1\z/,
          _,
          %{view: view} = context do
    assert point(context, 9, "owner_messages_per_card") == 2
    assert has_element?(view, "#measure-owner_messages_per_card-value", "2")
    assert has_element?(view, "#measure-owner_messages_per_card[data-state=warning]")
    assert has_element?(view, "#measure-owner_messages_per_card", "under 1")
    :ok
  end

  # Scenario: The tray shows only the ten measures

  defgiven ~r/^Gitea merged the pull requests of Cards A and B today\z/, _, _context do
    [a, b] = cards(2)
    merged(a, at(9, 0))
    merged(b, at(10, 0))
    :ok
  end

  defthen ~r/^the tray shows six measures of the group Speed and four of the group Reliability\z/,
          _,
          %{view: view} do
    # The tray holds the sections Speed and Reliability (conductor#582), and Speed holds the page load (conductor#611).
    for {section, names} <- [
          {"speed",
           ~w(cards_merged queue_wait build_to_merge ci_rounds ci_round_minutes page_load)},
          {"reliability",
           ~w(delays change_failure_rate owner_messages_per_card rule_breaks_per_100)}
        ] do
      doc = LazyHTML.from_fragment(render(element(view, "#performance-#{section}")))

      assert doc |> LazyHTML.query("[data-measure]") |> LazyHTML.attribute("id") ==
               Enum.map(names, &"measure-#{&1}")
    end

    :ok
  end

  defthen ~r/^it shows no Owner touches, Owner moves, Owner merges, time to restore, tokens per card or deploy frequency\z/,
          _,
          %{view: view} do
    for name <-
          ~w(owner_touches_per_card owner_moves owner_merges time_to_restore tokens_per_card deploy_frequency),
        do: refute(has_element?(view, "#measure-#{name}"))

    # No code of lib/ names an old measure, or an old read of the merge history (the Card's Success Criteria).
    files = Path.wildcard("lib/**/*.{ex,exs,heex}")
    assert length(files) > 100

    old =
      ~w(owner_touches_per_card owner_moves owner_merges time_to_restore tokens_per_card deploy_frequency) ++
        ~w(GitHost.history MergeTable.merged_between MergeTable.mark_deploy_failed Performance.weeks)

    # "Cards done per day" reads the days that Conductor saved under the old name of their count (conductor#733).
    saved_days = [
      {"lib/conductor/core/measures.ex", "deploy_frequency"},
      {"lib/conductor/runtime/state_keeper/performance_recorder.ex", "deploy_frequency"}
    ]

    assert for(file <- files, name <- old, File.read!(file) =~ name, do: {file, name}) --
             saved_days == []

    :ok
  end

  # Scenario: A measure with no data is not measured

  defgiven ~r/^no Card merged today\z/, _, _context do
    assert {:ok, []} = Fake.merged_since(DateTime.to_iso8601(@midnight))
    :ok
  end

  defthen ~r/^"Build to merge" shows "not measured", not 0\z/, _, %{view: view} = context do
    assert point(context, 11, "build_to_merge") == :not_measured
    assert has_element?(view, "#measure-build_to_merge-value", "not measured")
    # A count of no merge is a count: 0 Cards merged.
    assert point(context, 11, "cards_merged") == 0
    :ok
  end

  # The time `hour`:`minute` EST today.
  defp at(hour, minute), do: DateTime.add(@midnight, hour * 3600 + minute * 60)

  defp unix(at), do: DateTime.to_unix(at)

  # The Measures Sensor reads today at `now`, then the Owner opens the page and the test reads the page's one Query.
  defp open(conn, now) do
    MeasuresPass.run(now)
    {:ok, view, _html} = live(conn, "/progress")
    _html = loaded(view)
    {:ok, today} = Performance.today(Scope.for_account(LinuxUserHeader.owner(), :owner))
    assert today.period == "last-24-hours"
    %{view: view, today: today}
  end

  # The value of the measure `name` at the hour that starts at `hour`:00 EST from today's midnight.
  defp point(%{today: today}, hour, name), do: value_at(today, at(hour, 0), name)
end
