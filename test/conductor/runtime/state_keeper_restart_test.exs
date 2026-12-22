defmodule Conductor.Runtime.StateKeeperRestartTest do
  # conductor#336: CI run 19304 lost the whole app partway through the suite. A StateKeeper that crashed while no test
  # owned the sandbox crashed again at each restart, in its first read of the `card_states` table, so the supervisors
  # reached their max restarts and the Repo stopped. Each later test then failed in its setup.
  # Not async, and no sandbox owner on purpose: the StateKeeper restarts as it does between two tests.
  #
  # conductor#541: this file keeps the rule "Conductor ends an Engineer of a Card it does not hold only after it reads
  # the Card from Gitea". An empty StateKeeper ended each running Engineer at the first Engineers Fact.
  #
  # conductor#542: this file also holds "An unread Card keeps its open Stop" after an empty restart: the Board Sensor
  # reads the Card of each open Stop that the StateKeeper does not hold, and only that read ends the Stop.
  #
  # conductor#545: this file keeps the rules "The StateKeeper starts empty" and "A restart holds each request to run a
  # Check again". The StateKeeper keeps no copy of a Card's Facts, and rebuilds each request from the args of its fix
  # job in the job queue.
  #
  # conductor#546: this file keeps the rule "Conductor's database holds no saved copy of the Card Facts". A migration
  # drops the `card_states` table, so a restart can read each Card only from Gitea.
  use ExUnit.Case, async: false

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.Core.Events.WorkEnded
  alias Conductor.Core.Facts.Column
  alias Conductor.Core.Facts.PullRequest
  alias Conductor.Core.Lifecycle.Checks.CIGreen
  alias Conductor.Core.Lifecycle.Checks.CodeReviewPassed
  alias Conductor.DataCase
  alias Conductor.FakeAISession
  alias Conductor.Inputs.Sensors.Board
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.EventBus
  alias Conductor.Runtime.ObanUniqueJob
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.StateKeeper.Stops
  alias Conductor.Runtime.Storage.Repo
  alias Conductor.Runtime.Storage.Stop

  test "a StateKeeper that restarts with no sandbox owner starts empty, and the app keeps running" do
    app = Process.monitor(Process.whereis(Conductor.Supervisor))
    old = Process.whereis(StateKeeper)
    keeper = Process.monitor(old)

    Process.exit(old, :kill)

    assert_receive {:DOWN, ^keeper, :process, ^old, :killed}
    refute_receive {:DOWN, ^app, :process, _pid, _reason}, 500

    new = Process.whereis(StateKeeper)
    assert is_pid(new) and new != old
    assert %{cards: cards} = :sys.get_state(new)
    assert cards == %{}

    #   Scenario: The restart test runs after a crash of the StateKeeper (conductor#703)
    #     Given the test before it killed the StateKeeper
    #     When the restart test drains the job queue
    #     Then Oban is running
    # The other tests of this file restart the StateKeeper right after this crash. The work supervisor allows 3 crashes
    # in 5 s, so a `restart/0` that crashes the StateKeeper would stop it here, and Oban with it.
    supervisor = Process.whereis(Conductor.WorkSupervisor)
    oban = Oban.whereis(Oban)
    DataCase.setup_sandbox(%{async: false})
    for _test <- 1..3, do: restart()

    assert %{failure: 0} = Oban.drain_queue(queue: :default)
    assert Process.whereis(Conductor.WorkSupervisor) == supervisor
    assert is_pid(oban) and Oban.whereis(Oban) == oban
  end

  test "a StateKeeper that restarts empty ends a running Engineer only after the Board Sensor reads its Card" do
    DataCase.setup_sandbox(%{async: false})
    start_supervised!(Fake)
    start_supervised!(FakeAISession)
    going_on = "conductor##{System.unique_integer([:positive])}"
    done = "conductor##{System.unique_integer([:positive])}"
    :ok = Fake.add(going_on, "Build")
    :ok = Fake.add(done, "Done")
    FakeAISession.start(going_on, "the Engineer's first prompt")
    FakeAISession.start(done, "the Engineer's first prompt")

    restart()
    :ok = EventBus.subscribe()

    # The first Board read reads the Card in Build. Only after it does the Engineers Sensor send its Fact
    # (conductor#689): no Engineer ends, and the Board Sensor gets the Card in Done to read too.
    :ok = Board.read_all()
    StopsPass.run(~U[2026-12-18 15:00:00Z])
    Oban.drain_queue(queue: :default)
    refute_received {:event, %WorkEnded{}}
    assert FakeAISession.stops() == []
    assert Enum.sort(StateKeeper.cards_in(["Build", "Review"])) == Enum.sort([going_on, done])

    # The next Board read: Gitea says that one Card is Done, so only its Engineer ends.
    :ok = Board.read_all()
    StopsPass.run(~U[2026-12-18 15:01:00Z])
    Oban.drain_queue(queue: :default)
    assert_received {:event, %WorkEnded{card: ^done, why: :done}}
    refute_received {:event, %WorkEnded{card: ^going_on}}
    assert FakeAISession.stops() == [done]
    assert FakeAISession.running?(going_on)
  end

  test "a StateKeeper that restarts empty keeps an open Stop until the Board Sensor reads its Card" do
    DataCase.setup_sandbox(%{async: false})
    start_supervised!(Fake)
    start_supervised!(FakeAISession)
    done = "conductor##{System.unique_integer([:positive])}"
    :ok = Fake.add(done, "Done")

    restart()

    # The Owner moved the Card into Done while Conductor was down; its Stop of the Owner's decision is still open.
    stop =
      Repo.insert!(%Stop{card: done, cause: "owner-decision", began_at: ~U[2026-12-18 14:00:00Z]})

    # The first Clock Fact keeps the Stop, and the Board Sensor gets the Card to read.
    StopsPass.run(~U[2026-12-18 15:00:00Z])
    assert [%{id: id, ended_at: nil}] = stops(done)
    assert id == stop.id
    assert done in StateKeeper.cards_in(["Build", "Review"])

    # The Board read: Gitea says that the Card is Done, so the Stop ends, and no Stop starts.
    :ok = Board.read_all()
    StopsPass.run(~U[2026-12-18 15:01:00Z])
    assert [%{id: ^id, ended_at: %DateTime{}}] = stops(done)
    refute done in StateKeeper.cards_in(["Build", "Review"])
  end

  # conductor#545, the rule "The StateKeeper starts empty".
  test "a StateKeeper that restarts holds no Card, however many Cards it held" do
    DataCase.setup_sandbox(%{async: false})
    card = "conductor##{System.unique_integer([:positive])}"
    :ok = StateKeeper.update(%Column{card: card, column: "Review"})
    :ok = StateKeeper.update(%PullRequest{card: card, number: 7, head: "c0ffee1", ci: "success"})
    assert card in StateKeeper.cards()

    restart()

    assert StateKeeper.cards() == []
    assert :sys.get_state(StateKeeper).cards == %{}
    assert StateKeeper.column(card) == :unknown
  end

  # conductor#545, the rule "A restart holds each request to run a Check again".
  test "a restart rebuilds each request to run a Check again from the stored fix jobs, the newest of each Check" do
    DataCase.setup_sandbox(%{async: false})
    card = "conductor##{System.unique_integer([:positive])}"

    # Two requests to run CodeReviewPassed again, and one of CIGreen, each kept with its fix; and a job that names a
    # Check that no longer exists.
    fix(card, "review_code", "CodeReviewPassed", "1797000000")
    fix(card, "review_code", "CodeReviewPassed", "1797000600")
    fix(card, "tell_engineer", "CIGreen", "1797000300")
    fix(card, "tell_engineer", "OldCheck", "1797000900")
    restart()

    # The first Fact of the Card puts the requests first.
    :ok = StateKeeper.update(%Column{card: card, column: "Build"})

    assert Conductor.StateKeeperReads.facts(card).run_again == %{
             CodeReviewPassed => "1797000600",
             CIGreen => "1797000300"
           }
  end

  # conductor#546, the rule "Conductor's database holds no saved copy of the Card Facts".
  test "the database holds no card_states table, so a restarted StateKeeper reads each Card from Gitea" do
    DataCase.setup_sandbox(%{async: false})
    start_supervised!(Fake)
    card = "conductor##{System.unique_integer([:positive])}"
    :ok = StateKeeper.update(%Column{card: card, column: "Build"})
    :ok = Fake.add(card, "Review")

    assert Repo.query!("select name from sqlite_master where name = 'card_states'").rows == []

    restart()
    assert StateKeeper.column(card) == :unknown

    :ok = Board.read_all()
    assert StateKeeper.column(card) == "Review"
  end

  # The fix job `command` of a request to run `check` again at `again`, as `CheckRanAgain` names it (conductor#545).
  defp fix(card, command, check, again),
    do:
      :ok =
        ObanUniqueJob.enqueue(
          %{
            command: String.to_existing_atom(command),
            card: card,
            fingerprint: "#{card}:#{check}:#{again}",
            check: check,
            again: again
          },
          "A test of conductor#545 runs the Check again."
        )

  # An empty StateKeeper, with no crash. A crash counts against the restart limit of the work supervisor, 3 in 5 s.
  # Past it the supervisor stops, and Oban with it, so the test that runs then fails. Only the first test needs a crash.
  defp restart do
    :ok = Supervisor.terminate_child(Conductor.WorkSupervisor, StateKeeper)
    {:ok, _pid} = Supervisor.restart_child(Conductor.WorkSupervisor, StateKeeper)
    :ok
  end

  defp stops(card) do
    {:ok, stops} = Stops.of_card(card)
    stops
  end
end
