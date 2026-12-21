defmodule Conductor.Features.Conductor20Test do
  # dendral/conductor#20: Conductor moves a Card on the board's data: the drag into Build starts an Engineer, green CI
  # and the merge move the Card.
  # Each step runs the board reconcile on the test GitHost (test/support/adapters/git_host/fake.ex) and the test Engineer
  # (test/support/fake_ai_session.ex), then runs the Commands it picked. The Gitea answers of the same calls are contract
  # tests on recorded cassettes (test/conductor/adapters/git_host/gitea_test.exs); the clone and the tmux session of the
  # Claude Code Engineer are unit tests (test/conductor/adapters/ai_session/claude_code_test.exs).
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper, the test GitHost and the test Engineer are named processes, and ObanUniqueJob writes to
  # the shared sandbox.
  use Cabbage.Feature, async: false, file: "conductor-20.feature"

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.BoardActions
  alias Conductor.FakeAISession
  alias Conductor.Inputs.Sensors.Board
  alias Conductor.Runtime.Poller
  alias Conductor.Runtime.StateKeeper

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    BoardActions.start_board()
  end

  # Scenario: The owner's drag into Build starts an Engineer

  defgiven ~r/^a valid Card in the Draft column of the Conductor project\z/, _, _ do
    # The Poller as the app starts it, with the interval of the config; manual, so the test ticks it.
    every = Application.fetch_env!(:conductor, Poller)[:every]

    start_supervised!(
      Poller.child_spec(run: &Board.read_all/0, every: every, mode: :manual, name: __MODULE__)
    )

    tick()
    assert FakeAISession.starts() == []
    {:ok, %{every: every}}
  end

  defwhen ~r/^the Owner drags the Card into the Build column\z/, _, %{card: card} do
    Fake.move(card, "Build")
    :ok
  end

  defthen ~r/^within 10 seconds Conductor starts one Engineer on the Card in its own clone\z/,
          _,
          %{
            every: every,
            card: card
          } do
    # The next tick of the Poller comes at most `every` milliseconds after the drag.
    assert every <= 10_000
    tick()
    run_commands()

    assert FakeAISession.starts() == [card]
  end

  defthen ~r/^the Card gets the Building label\z/, _, %{card: card} do
    assert Fake.labels(card) == ["Building"]
  end

  # Scenario: A Card in Build gets one Engineer only

  defgiven ~r/^a Card in Build with a running Engineer\z/, _, %{card: card} do
    Fake.move(card, "Build")
    reconcile()
    assert FakeAISession.starts() == [card]
    :ok
  end

  defwhen ~r/^Conductor restarts and reads the board again\z/, _, _ do
    # The StateKeeper reads its saved Facts back (conductor#37), so the restart publishes no Event for this Card.
    :ok = Supervisor.terminate_child(Conductor.WorkSupervisor, StateKeeper)
    {:ok, _pid} = Supervisor.restart_child(Conductor.WorkSupervisor, StateKeeper)
    reconcile()
    :ok
  end

  defthen ~r/^Conductor starts no second Engineer on the Card\z/, _, %{card: card} do
    assert FakeAISession.starts() == [card]
  end

  # Scenario: A Card whose pull request passed CI moves to Review

  defgiven ~r/^a Card in Build whose pull request says "Closes" the Card and whose CI passed\z/,
           _,
           %{card: card} do
    Fake.move(card, "Build")
    Fake.open_pull_request(card, "c0ffee1")
    Fake.ci_passed(card)
    :ok
  end

  defwhen ~r/^Conductor reads the board\z/, _, _ do
    # The first read runs the code review of the green commit, and the next read finds its Pass (conductor#630): the
    # test Reviewer passes every pull request.
    reconcile()
    reconcile()
    :ok
  end

  defthen ~r/^Conductor moves the Card into the Review column\z/, _, %{card: card} do
    assert Fake.column(card) == {:ok, "Review"}
  end

  # Scenario: A Card whose pull request merged moves to Done

  defgiven ~r/^a Card in Review whose pull request the Owner merged\z/, _, %{card: card} do
    Fake.move(card, "Review")
    Fake.open_pull_request(card, "c0ffee1")
    Fake.ci_passed(card)
    Fake.owner_merges(card)
    :ok
  end

  defthen ~r/^Conductor moves the Card into the Done column\z/, _, %{card: card} do
    assert Fake.column(card) == {:ok, "Done"}
    assert Fake.merges(card) == 0

    # A second run reads the same Stage, and moves nothing.
    moves = Fake.moves(card)
    reconcile()
    assert Fake.moves(card) == moves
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
