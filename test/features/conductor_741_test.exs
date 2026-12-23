defmodule Conductor.Features.Conductor741Test do
  # dendral/conductor#741: a Card that someone closed in Build leaves the Build queue. Before it, Conductor stopped the
  # Engineer of the closed Card, then started a new one, and dropped each later stop as a repeat of the first.
  # The scenarios run Poller passes (the board reconcile, the Engineers Sensor and the Clock) on the test GitHost
  # (test/support/adapters/git_host/fake.ex) and the test Engineer (test/support/fake_ai_session.ex), then run the
  # Commands they picked. Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in
  # test/**. Not async: the StateKeeper, the test GitHost and the test Engineer are named processes.
  use Cabbage.Feature, async: false, file: "conductor-741.feature"

  import Conductor.BoardActions, only: [drag_into_build: 1]

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.BoardActions
  alias Conductor.FakeAISession
  alias Conductor.Inputs.Sensors.Board
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.StateKeeper
  alias Conductor.StateKeeperReads

  # Wed 2026-12-23, 3:00 PM EST.
  @t0 ~U[2026-12-23 20:00:00Z]

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    BoardActions.start_board()
  end

  # Scenario: The TechLead closes a Card in Build

  defgiven ~r/^the Engineer of Card A runs, and Card A is in Build\z/, _, %{card: card} do
    in_build(card)
  end

  defwhen ~r/^the TechLead closes the issue of Card A\z/, _, %{card: card} do
    Fake.close(card)
    pass(10)
  end

  defthen ~r/^Conductor stops the Engineer\z/, _, %{card: card} do
    assert FakeAISession.stops() == [card]
    refute FakeAISession.running?(card)
    :ok
  end

  defthen ~r/^Conductor starts no new Engineer for Card A at any later pass\z/, _, %{card: card} do
    for n <- 2..6, do: pass(n * 10)
    assert FakeAISession.starts() == [card]
    refute FakeAISession.running?(card)
    # The Card is over, so it waits on nobody.
    {:ok, stops} = StateKeeper.stops_of(card)
    assert Enum.all?(stops, & &1.ended_at)
    :ok
  end

  # Scenario: Conductor restarts with a closed Card in Build

  defgiven ~r/^Card A is closed and still in the column Build\z/, _, %{card: card} do
    closed_in_build(card)
  end

  # The StateKeeper starts with no Card (conductor#545): the board reconcile of the first Poller pass reads them.
  defwhen ~r/^Conductor starts\z/, _, _context do
    :ok = Supervisor.terminate_child(Conductor.WorkSupervisor, StateKeeper)
    {:ok, _pid} = Supervisor.restart_child(Conductor.WorkSupervisor, StateKeeper)
    for n <- 2..6, do: pass(n * 10)
    :ok
  end

  defthen ~r/^Conductor starts no Engineer for Card A\z/, _, %{card: card} do
    # The Board Sensor read the Card in Build again, so the queue saw it.
    assert StateKeeperReads.stage(card) == :build
    assert FakeAISession.starts() == [card]
    refute FakeAISession.running?(card)
    :ok
  end

  # Scenario: The TechLead opens the Card again

  defgiven ~r/^Card A is closed and in the column Build\z/, _, %{card: card} do
    closed_in_build(card)
  end

  defwhen ~r/^the TechLead opens the issue of Card A again\z/, _, %{card: card} do
    Agent.update(Fake, &put_in(&1[card].state, "open"))
    pass(20)
  end

  defthen ~r/^Card A waits in the Build queue as before\z/, _, %{card: card} do
    # The Engineer limit has room, so the queue starts its Engineer at once.
    assert FakeAISession.starts() == [card, card]
    assert FakeAISession.running?(card)

    # The stop of its first Engineer drops no later stop: a second close ends the second Engineer too.
    pass(30)
    Fake.close(card)
    pass(40)
    assert FakeAISession.stops() == [card, card]
    refute FakeAISession.running?(card)
    :ok
  end

  # A Card in Build whose Engineer runs: the Owner's drag into Build, and a pass that finds its Engineer.
  defp in_build(card) do
    drag_into_build(card)
    pass(0)
    assert FakeAISession.starts() == [card]
    assert FakeAISession.running?(card)
    :ok
  end

  # A Card that the TechLead closed in Build, and whose Engineer Conductor stopped.
  defp closed_in_build(card) do
    in_build(card)
    Fake.close(card)
    pass(10)
    refute FakeAISession.running?(card)
    :ok
  end

  # One Poller pass, `seconds` after @t0: the board reconcile, the Engineers Sensor and the Clock, then each Command it
  # picked.
  defp pass(seconds) do
    :ok = Board.read_all()
    StopsPass.run(DateTime.add(@t0, seconds))
    Oban.drain_queue(queue: :default)
    :ok
  end
end
