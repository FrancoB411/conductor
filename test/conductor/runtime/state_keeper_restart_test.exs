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
  use ExUnit.Case, async: false

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.Core.Events.WorkEnded
  alias Conductor.DataCase
  alias Conductor.FakeAISession
  alias Conductor.Inputs.Sensors.Board
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.EventBus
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

    old = Process.whereis(StateKeeper)
    keeper = Process.monitor(old)
    Process.exit(old, :kill)
    assert_receive {:DOWN, ^keeper, :process, ^old, :killed}
    wait_for_new(old)
    :ok = EventBus.subscribe()

    # The Engineers Fact before the first Board read: no Engineer ends, and the Board Sensor gets both Cards to read.
    StopsPass.run(~U[2026-12-18 15:00:00Z])
    Oban.drain_queue(queue: :default)
    refute_received {:event, %WorkEnded{}}
    assert FakeAISession.stops() == []
    assert Enum.sort(StateKeeper.cards_in(["Build", "Review"])) == Enum.sort([going_on, done])

    # The Board read: Gitea says that one Card is Done, so only its Engineer ends.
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

    old = Process.whereis(StateKeeper)
    keeper = Process.monitor(old)
    Process.exit(old, :kill)
    assert_receive {:DOWN, ^keeper, :process, ^old, :killed}
    wait_for_new(old)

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

  defp stops(card) do
    {:ok, stops} = Stops.of_card(card)
    stops
  end

  # The supervisor starts the new StateKeeper after the DOWN message of the old one.
  defp wait_for_new(old) do
    case Process.whereis(StateKeeper) do
      pid when is_pid(pid) and pid != old -> _state = :sys.get_state(pid)
      _none -> wait_for_new(old)
    end
  end
end
