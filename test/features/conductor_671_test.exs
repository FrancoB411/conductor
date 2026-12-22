defmodule Conductor.Features.Conductor671Test do
  # dendral/conductor#671: each chart of the Progress tray names one cause. The CI wait is split into the rounds per
  # Card and the minutes per round, and the lead time into the wait for an Engineer and the work. The Delays are those
  # that wait on the Owner. The change failure rate counts a failed Deploy and a RollBack.
  # The steps give Conductor the data it reads, as test/features/conductor_581_test.exs does. The Deploy scenarios call
  # the real `Deploy.Failed` and `Deploy.RollBack` of a copy whose home is a temporary folder. Then a later good Deploy
  # deletes the failed-commit file, so the rate must come from Conductor's own record.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper, the test GitHost and the Deploy config are shared.
  use Cabbage.Feature, async: false, file: "conductor-671.feature"
  use Conductor.MeasuresWorld

  import Phoenix.ConnTest
  import Phoenix.LiveViewTest
  import ConductorWeb.DisplayLoads, only: [loaded: 1]

  alias Conductor.BoardActions
  alias Conductor.DeployWorld
  alias Conductor.Inputs.MeasuresPass
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.Deploy.Failed
  alias Conductor.Runtime.Deploy.RollBack
  alias Conductor.Runtime.Storage.Repo
  alias Conductor.Runtime.Storage.Stop

  @endpoint ConductorWeb.Endpoint

  # Today is Thu 2026-12-17 in the Owner's time zone, America/New_York: it starts at midnight EST, 05:00 UTC.
  @midnight ~U[2026-12-17 05:00:00Z]

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    {:ok, _card} = BoardActions.start_board()
    %{conn: build_conn()}
  end

  # Scenario: Many CI rounds

  defgiven ~r/^a merged Card had 5 CI rounds of 4 minutes each\z/, _, _context do
    [card] = cards(1)

    for round <- 1..5,
        do: stop(card, "ci-running", at(8, 10 * round), at(8, 10 * round + 4))

    merged(card, at(9, 30))
    :ok
  end

  defwhen ~r/^the tray shows the (?:CI|lead time) charts\z/, _, %{conn: conn} do
    {:ok, %{view: open(conn)}}
  end

  defthen ~r/^"CI rounds per Card" shows 5 against its budget of 3\z/, _, %{view: view} do
    assert has_element?(view, "#measure-ci_rounds", "CI rounds per Card")
    assert shown(view, "ci_rounds") == "5"
    assert has_element?(view, "#measure-ci_rounds-note", "goal 3")
    # 5 is over the budget of 3, and not far over it.
    assert has_element?(view, "#measure-ci_rounds[data-state=warning]")
    :ok
  end

  defthen ~r/^"Minutes per CI round" shows 4\z/, _, %{view: view} do
    assert has_element?(view, "#measure-ci_round_minutes", "Minutes per CI round")
    assert shown(view, "ci_round_minutes") == "4min"
    # Each round is short, so only the count of the rounds is off its goal.
    assert has_element?(view, "#measure-ci_round_minutes[data-state=success]")
    :ok
  end

  # Scenario: A Card waits for an Engineer

  defgiven ~r/^a Card waited 3 hours in the Build queue and its Engineer worked 2 hours to the merge\z/,
           _,
           _context do
    [card] = cards(1)
    action(card, "move_into_build", "done", at(4, 0))
    stop(card, "engineer-waiting", at(4, 0), at(7, 0))
    action(card, "start_engineer", "done", at(7, 0))
    merged(card, at(9, 0))
    :ok
  end

  defthen ~r/^"Wait for an Engineer" shows 3 hours and "Build to merge" shows 2 hours\z/,
          _,
          %{view: view} do
    assert has_element?(view, "#measure-queue_wait", "Wait for an Engineer")
    assert shown(view, "queue_wait") == "3h"
    assert has_element?(view, "#measure-build_to_merge", "Build to merge")
    assert shown(view, "build_to_merge") == "2h"
    :ok
  end

  # Scenario: Delays that wait on the Owner

  defgiven ~r/^one Delay of a Stop that the Owner ends and three Delays of Stops that CI ends\z/,
           _,
           _context do
    for cause <- ~w(owner-decision ci-running ci-running ci-running) do
      [card] = cards(1)

      Repo.insert!(%Stop{
        card: card,
        cause: cause,
        began_at: at(10, 30),
        ended_at: at(11, 30),
        ended_by: "test",
        delayed_at: at(11, 0)
      })
    end

    :ok
  end

  defwhen ~r/^the tray counts Delays\z/, _, %{conn: conn} do
    {:ok, %{view: open(conn)}}
  end

  defthen ~r/^the Delays chart shows 1\z/, _, %{view: view} do
    assert shown(view, "delays") == "1"
    assert has_element?(view, "#measure-delays-note", "1 in 24 h")
    :ok
  end

  # Scenario: A failed Deploy after a merge

  defgiven ~r/^a merge, and a Deploy of its commit that failed its smoke test\z/, _, _context do
    commit = merge_in_copy()
    :ok = Failed.record("blue", commit, "smoke test", "its web page: HTTP 500")
    # The check of Deploy hands each failure to the StateKeeper at once, and again at each check.
    assert Failed.report() == commit
    assert Failed.report() == commit
    good_deploy()
  end

  # Scenario: A RollBack

  defgiven ~r/^a merge, and a RollBack of its copy within 300 seconds of the hand-over\z/,
           _,
           _context do
    commit = merge_in_copy()

    # Blue took the lock at the commit and crashed: its process is gone. Green takes the lock back.
    {pid, 0} = System.cmd("sh", ["-c", "echo $$"])

    watch =
      RollBack.watch(%{copy: "blue", commit: commit, pid: String.to_integer(String.trim(pid))})

    assert watch.secs == 300
    assert RollBack.record(watch, "green", "the-commit-before") =~ "(RollBack)"
    assert Failed.report() == commit
    good_deploy()
  end

  defwhen ~r/^the tray counts the change failure rate\z/, _, %{conn: conn} do
    {:ok, %{view: open(conn)}}
  end

  defthen ~r/^that merge counts as one failed change\z/, _, %{view: view} do
    # One of the two merges failed.
    assert shown(view, "change_failure_rate") == "50%"
    :ok
  end

  # Two merges with green statuses on master. This Conductor is the copy Green, with its home in a temporary folder.
  # Gives the merge commit of the second one.
  defp merge_in_copy do
    [good, bad] = cards(2)
    merged(good, at(9, 0))
    merged(bad, at(9, 30))

    home = Path.join(System.tmp_dir!(), "conductor-671-#{System.unique_integer([:positive])}")
    File.mkdir_p!(home)
    on_exit(fn -> File.rm_rf!(home) end)
    DeployWorld.configure(%{home: home}, "green", watch_secs: 300)

    # The time of the failure is the time of the last Clock Fact.
    StopsPass.run(at(9, 40))
    "merge-of-#{bad}"
  end

  # The next Deploy passes: it deletes the failed-commit file, and the StateKeeper forgets the last failed Deploy.
  defp good_deploy do
    :ok = Failed.clear()
    assert Failed.report() == nil
    :ok
  end

  # The time `hour`:`minute` EST today.
  defp at(hour, minute), do: DateTime.add(@midnight, hour * 3600 + minute * 60)

  # The Measures Sensor reads the window at 11:45 AM, then the Owner opens the page.
  defp open(conn) do
    MeasuresPass.run(at(11, 45))
    {:ok, view, _html} = live(conn, "/progress")
    _html = loaded(view)
    view
  end

  # The value and the unit that the tile of `name` shows.
  defp shown(view, name) do
    view
    |> element("#measure-#{name}-value")
    |> render()
    |> LazyHTML.from_fragment()
    |> LazyHTML.text()
    |> String.split()
    |> Enum.join(" ")
  end
end
