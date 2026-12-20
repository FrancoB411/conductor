defmodule Conductor.Features.Conductor581Test do
  # dendral/conductor#581: the StateKeeper computes today's six Performance measures by the hour at each read of the
  # Progress page: Cards merged per hour, lead time and CI wait per Card (p90) in Speed; Delays, change failure rate
  # and Owner messages per Card in Reliability.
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

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.BoardActions
  alias Conductor.FakeAISession
  alias Conductor.Inputs.API.Queries.Performance
  alias Conductor.Inputs.MeasuresPass
  alias Conductor.Runtime.Storage.Action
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

  # Scenario: The lead time starts at the move into Build

  defgiven ~r/^the TechLead moved Card A into Build at 8:00 today, and Gitea merged A at 9:30\z/,
           _,
           _context do
    [a] = cards(1)
    action(a, "move_into_build", "done", at(8, 0))
    # The Engineer of A started after the move: the move starts the lead time.
    action(a, "start_engineer", "done", at(8, 20))
    merged(a, at(9, 30))
    :ok
  end

  defwhen ~r/^the Owner opens the Progress page\z/, _, %{conn: conn} do
    {:ok, open(conn, at(11, 45))}
  end

  defthen ~r/^"Lead time" at 9 AM shows 1\.5 h\z/, _, %{view: view} = context do
    assert point(context, 9, "lead_time") == 5400
    # No Card merged before 9 AM: no lead time, not 0.
    assert point(context, 8, "lead_time") == :not_measured
    # The later hours cover the Cards merged since midnight: the same 1.5 h.
    assert has_element?(view, "#measure-lead_time-value", "1.5 h")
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

  defthen ~r/^"Lead time" counts B from 8:10\z/, _, %{view: view} = context do
    assert point(context, 9, "lead_time") == 3600
    assert has_element?(view, "#measure-lead_time-value", "1 h")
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

  defgiven ~r/^a Stop of Card D passed the time budget of its Cause at 11:15 today\z/,
           _,
           _context do
    [d] = cards(1)

    Repo.insert!(%Stop{
      card: d,
      cause: "ci-failed",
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

  # Scenario: The Owner sees the slowest CI waits

  defgiven ~r/^ten Cards merged today, and their ci-running Stops sum to 5 to 50 minutes for each Card\z/,
           _,
           _context do
    for {card, n} <- Enum.with_index(cards(10), 1) do
      began = at(8, n)

      # The Card of 20 minutes waited twice: 8 and 12 minutes. A red CI is no wait on CI.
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

  defthen ~r/^"CI wait per Card \(p90\)" shows the 90th percentile of the ten sums\z/,
          _,
          %{view: view} = context do
    # The sums are 5, 10, ... 50 minutes: the 9th of the ten, 45 minutes, is the 90th percentile.
    assert point(context, 10, "ci_wait") == 45 * 60
    assert has_element?(view, "#measure-ci_wait-value", "45 min")
    # 45 minutes is over 30: far off goal, red (conductor#582).
    assert has_element?(view, "#measure-ci_wait[data-state=error]")
    :ok
  end

  # Scenario: The Owner sees the messages per Card

  defgiven ~r/^the Owner typed 4 lines in the TechLead chat today, and 2 Cards merged today\z/,
           _,
           _context do
    [a, b] = cards(2)
    merged(a, at(9, 0))
    merged(b, at(9, 30))

    # 4 lines of the Owner today, one of yesterday, and Conductor's to-do list, which is no line of the Owner.
    lines = for n <- 1..4, do: %{at: unix(at(8, n)), text: "Owner line #{n}"}
    yesterday = %{at: unix(DateTime.add(@midnight, -60)), text: "Yesterday"}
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

  # Scenario: The tray shows only the seven measures

  defgiven ~r/^Gitea merged the pull requests of Cards A and B today\z/, _, _context do
    [a, b] = cards(2)
    merged(a, at(9, 0))
    merged(b, at(10, 0))
    :ok
  end

  defthen ~r/^the tray shows four measures of the group Speed and three of the group Reliability\z/,
          _,
          %{view: view} do
    # The tray holds the sections Speed and Reliability (conductor#582), and Speed holds the page load (conductor#611).
    for {section, names} <- [
          {"speed", ~w(cards_merged lead_time ci_wait page_load)},
          {"reliability", ~w(delays change_failure_rate owner_messages_per_card)}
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

    assert for(file <- files, name <- old, File.read!(file) =~ name, do: {file, name}) == []

    :ok
  end

  # Scenario: A measure with no data is not measured

  defgiven ~r/^no Card merged today\z/, _, _context do
    assert {:ok, []} = Fake.merged_since(DateTime.to_iso8601(@midnight))
    :ok
  end

  defthen ~r/^"Lead time" shows "not measured", not 0\z/, _, %{view: view} = context do
    assert point(context, 11, "lead_time") == :not_measured
    assert has_element?(view, "#measure-lead_time-value", "not measured")
    # A count of no merge is a count: 0 Cards merged.
    assert point(context, 11, "cards_merged") == 0
    :ok
  end

  # The time `hour`:`minute` EST today.
  defp at(hour, minute), do: DateTime.add(@midnight, hour * 3600 + minute * 60)

  defp unix(at), do: DateTime.to_unix(at)

  defp cards(n), do: for(_n <- 1..n, do: "conductor##{System.unique_integer([:positive])}")

  # Gitea merged the pull request of `card` at `merged_at`, and the statuses of its merge commit on master give `ci`.
  defp merged(card, merged_at, ci \\ "success"),
    do: Fake.put_merge(card, merged_at, "merge-of-#{card}", ci)

  # One entry of the Action log, as the StateKeeper writes it.
  defp action(card, command, result, at),
    do:
      Repo.insert!(%Action{card: card, command: command, reason: "test", result: result, at: at})

  defp stop(card, cause, began_at, ended_at),
    do:
      Repo.insert!(%Stop{
        card: card,
        cause: cause,
        began_at: began_at,
        ended_at: ended_at,
        ended_by: "engineer"
      })

  # The Measures Sensor reads today at `now`, then the Owner opens the page and the test reads the page's one Query.
  defp open(conn, now) do
    MeasuresPass.run(now)
    {:ok, view, _html} = live(conn, "/progress")
    _html = loaded(view)
    {:ok, today} = Performance.today(Scope.for_account(LinuxUserHeader.owner(), :owner))
    assert today.period == "2026-12-17"
    %{view: view, today: today}
  end

  # The value of the measure `name` at the hour that starts at `hour`:00 EST today.
  defp point(%{today: today}, hour, name) do
    %{measures: measures} = Enum.find(today.hours, &(&1.at == at(hour, 0)))
    Enum.find(measures, &(&1.name == name)).value
  end
end
