defmodule Conductor.Features.Conductor20Test do
  # dendral/conductor#20: Conductor moves a Card on the board's data: the drag into Build starts an Engineer, green CI
  # and the merge move the Card.
  # Each step runs the board reconcile on the test GitHost (test/support/fake_git_host.ex) and the test Shell
  # (test/support/fake_shell.ex), then runs the Commands it picked. The Gitea answers of the same calls are contract
  # tests on recorded cassettes (test/conductor/adapters/git_host/gitea_test.exs).
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper, the test GitHost and the test Shell are named processes, and ObanUniqueJob writes to
  # the shared sandbox.
  use Cabbage.Feature, async: false, file: "conductor-20.feature"

  alias Conductor.FakeGitHost
  alias Conductor.FakeShell
  alias Conductor.Inputs.Sensors.Board
  alias Conductor.Runtime.Poller
  alias Conductor.Runtime.StateKeeper

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    start_supervised!(FakeGitHost)
    start_supervised!(FakeShell)

    # Each scenario has its own Card, because the StateKeeper keeps the Cards of the earlier scenarios.
    number = System.unique_integer([:positive])
    FakeGitHost.add_card("conductor##{number}")
    {:ok, %{card: "conductor##{number}", number: number}}
  end

  # Scenario: The owner's drag into Build starts an Engineer

  defgiven ~r/^a valid Card in the Draft column of the Conductor project\z/, _, _ do
    # The Poller as the app starts it, with the interval of the config; manual, so the test ticks it.
    every = Application.fetch_env!(:conductor, Poller)[:every]

    start_supervised!(
      Poller.child_spec(run: &Board.read_all/0, every: every, mode: :manual, name: __MODULE__)
    )

    tick()
    assert FakeShell.sessions() == %{}
    {:ok, %{every: every}}
  end

  defwhen ~r/^the Owner drags the Card into the Build column\z/, _, %{card: card} do
    FakeGitHost.move(card, "Build")
    :ok
  end

  defthen ~r/^within 10 seconds Conductor starts one Engineer on the Card in its own clone\z/,
          _,
          %{
            every: every,
            number: number
          } do
    # The next tick of the Poller comes at most `every` milliseconds after the drag.
    assert every <= 10_000
    tick()
    run_commands()

    dir = "/engineers/conductor-#{number}"
    assert FakeShell.clones() == [{"ssh://git@dendral-git/dendral/conductor.git", dir}]
    assert FakeShell.sessions() == %{"card-conductor-#{number}" => {dir, "engineer --test"}}
  end

  defthen ~r/^the Card gets the Building label\z/, _, %{card: card} do
    assert FakeGitHost.labels(card) == ["Building"]
  end

  # Scenario: A Card in Build gets one Engineer only

  defgiven ~r/^a Card in Build with a running Engineer\z/, _, %{card: card} do
    FakeGitHost.move(card, "Build")
    reconcile()
    assert map_size(FakeShell.sessions()) == 1
    :ok
  end

  defwhen ~r/^Conductor restarts and reads the board again\z/, _, _ do
    # The StateKeeper holds its Facts in memory, so after the restart the walk of every Card is new and publishes again.
    :ok = Supervisor.terminate_child(Conductor.Supervisor, StateKeeper)
    {:ok, _pid} = Supervisor.restart_child(Conductor.Supervisor, StateKeeper)
    reconcile()
    :ok
  end

  defthen ~r/^Conductor starts no second Engineer on the Card\z/, _, %{number: number} do
    assert [_one] = FakeShell.clones()
    assert Map.keys(FakeShell.sessions()) == ["card-conductor-#{number}"]
  end

  # Scenario: A Card whose pull request passed CI moves to Review

  defgiven ~r/^a Card in Build whose pull request says "Closes" the Card and whose CI passed\z/,
           _,
           %{card: card} do
    FakeGitHost.move(card, "Build")
    FakeGitHost.open_pull_request(card, "c0ffee1")
    FakeGitHost.ci_passed(card)
    :ok
  end

  defwhen ~r/^Conductor reads the board\z/, _, _ do
    reconcile()
    :ok
  end

  defthen ~r/^Conductor moves the Card into the Review column\z/, _, %{card: card} do
    assert FakeGitHost.column(card) == {:ok, "Review"}
    # The Owner merges by hand until card 6b.
    assert FakeGitHost.merges(card) == 0
  end

  # Scenario: A Card whose pull request merged moves to Done

  defgiven ~r/^a Card in Review whose pull request the Owner merged\z/, _, %{card: card} do
    FakeGitHost.move(card, "Review")
    FakeGitHost.open_pull_request(card, "c0ffee1")
    FakeGitHost.ci_passed(card)
    FakeGitHost.owner_merges(card)
    :ok
  end

  defthen ~r/^Conductor moves the Card into the Done column\z/, _, %{card: card} do
    assert FakeGitHost.column(card) == {:ok, "Done"}
    assert FakeGitHost.merges(card) == 0

    # A second run reads the same Stage, and moves nothing.
    moves = FakeGitHost.moves(card)
    reconcile()
    assert FakeGitHost.moves(card) == moves
    assert List.last(moves) == "Done"
  end

  defp tick, do: assert(Periodic.Test.sync_tick(__MODULE__) == {:ok, :normal})

  # One run of the board reconcile, then the Commands it picked.
  defp reconcile do
    :ok = Board.read_all()
    run_commands()
  end

  # ObanUniqueJob runs each Command it holds (Oban runs no queue in the tests: config/test.exs).
  defp run_commands, do: Oban.drain_queue(queue: :default)
end
