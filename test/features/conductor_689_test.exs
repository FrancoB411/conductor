defmodule Conductor.Features.Conductor689Test do
  # dendral/conductor#689: after a start of Conductor, such as at a Deploy, the StateKeeper holds no Card of the Board
  # until the first Board read. Before it, the Engineers Sensor would name the Engineer of Dendral-Platform#679 by its
  # lowercase session name, under the Card dendral-platform#679 that does not exist. Then Dendral-Platform#679 looked
  # like it had no Engineer: it went back into the Build queue, got a second start and false Stops. So the Sensor sends
  # no Engineers Fact before the first Board read (the rule of conductor#649). The steps drive the Card through the
  # test GitHost (test/support/adapters/git_host/fake.ex), the test Engineer and the Clock.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper, the test GitHost and the test Engineer are named processes.
  use Cabbage.Feature, async: false, file: "conductor-689.feature"

  import Conductor.BoardActions, only: [reconcile: 0]

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.Core.Facts.Clock
  alias Conductor.Core.Facts.Engineer
  alias Conductor.FakeAISession
  alias Conductor.Inputs.Sensors.Engineers
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.StateKeeper.Stops
  alias Conductor.StateKeeperReads

  @card "Dendral-Platform#679"
  @t0 ~U[2026-12-21 21:41:00Z]

  setup tags do
    # The sandbox setup restarts the StateKeeper empty, as a start of Conductor does.
    Conductor.DataCase.setup_sandbox(tags)
    start_supervised!(Fake)
    start_supervised!(FakeAISession)
    :ok = Fake.add(@card, "Build")
    :ok
  end

  # Scenario: A Deploy while an Engineer of Dendral-Platform works

  defgiven ~r/^the Engineer session card-dendral-platform-679 runs for Dendral-Platform#679\z/,
           _,
           _state do
    # The Engineer started before the Deploy, so its start is no Command of this run of Conductor.
    FakeAISession.start(@card, "the Engineer's first prompt")
    assert FakeAISession.session(@card) == "card-dendral-platform-679"
    :ok
  end

  defgiven ~r/^Conductor starts and has not read the Board yet\z/, _, _state do
    assert StateKeeper.cards() == []
    refute StateKeeper.board_read?()
    :ok
  end

  defwhen ~r/^the Engineers Sensor reads the sessions\z/, _, _state do
    # A Clock Fact first: each Engineers Fact then keeps its time in `engineers_at`.
    :ok = StateKeeper.update_time(%Clock{now: @t0})
    StopsPass.run(@t0)
    Oban.drain_queue(queue: :default)
    :ok
  end

  defthen ~r/^it sends no Engineers Fact that names dendral-platform#679\z/, _, _state do
    assert StateKeeperReads.engineers() == []
    # No Engineers Fact came at all.
    assert :sys.get_state(StateKeeper).stops.engineers_at == nil
    :ok
  end

  defthen ~r/^Dendral-Platform#679 gets no engineer-waiting and no engineer-not-started Stop\z/,
          _,
          _state do
    # The first Board read, then the passes of the next 10 minutes, past the start budget of 5 minutes.
    reconcile()

    for seconds <- [10, 60, 6 * 60, 10 * 60] do
      StopsPass.run(DateTime.add(@t0, seconds))
      Oban.drain_queue(queue: :default)
    end

    assert StateKeeperReads.engineers() == [
             %Engineer{card: @card, session: "card-dendral-platform-679"}
           ]

    {:ok, stops} = Stops.of_card(@card)

    assert for(
             %{cause: cause} <- stops,
             cause in ["engineer-waiting", "engineer-not-started"],
             do: cause
           ) == []

    # No second start: the Engineer kept its Card, so Conductor started nothing.
    assert FakeAISession.starts() == [@card]
    :ok
  end

  # Scenario: After the first Board read

  defgiven ~r/^the first Board read after a start holds Dendral-Platform#679\z/, _, _state do
    FakeAISession.start(@card, "the Engineer's first prompt")
    reconcile()
    assert @card in StateKeeper.cards()
    assert StateKeeper.board_read?()
    :ok
  end

  defthen ~r/^the Engineers Fact names Dendral-Platform#679 with its capitals\z/, _, _state do
    assert StateKeeperReads.engineers() == [
             %Engineer{card: @card, session: "card-dendral-platform-679"}
           ]

    :ok
  end
end
