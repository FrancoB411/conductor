defmodule Conductor.Features.Conductor464Test do
  # dendral/conductor#464: one rule says when a Card's work is over (Conductor.Core.Work.over/2), and each Poller pass
  # stops the Engineer of each such Card, also after an end that Conductor missed. dendral-dashboard#237 was closed in
  # Build, and its Engineer ran for 16 hours. Scenarios 1 and 2 run Poller passes (the board reconcile, the Engineers
  # Sensor and the Clock) on the test GitHost (test/support/adapters/git_host/fake.ex) and the test Engineer
  # (test/support/fake_ai_session.ex), then run the Commands they picked. Scenario 3 reads the law over each Card state
  # (test/support/work_law.ex); the property test of the law is test/conductor/runtime/work_over_law_test.exs.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper, the test GitHost and the test Engineer are named processes.
  use Cabbage.Feature, async: false, file: "conductor-464.feature"

  import Conductor.BoardActions, only: [drag_into_build: 1]

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.BoardActions
  alias Conductor.FakeAISession
  alias Conductor.Inputs.Sensors.Board
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.StateKeeper.Stops
  alias Conductor.Runtime.StateKeeper.WorkLaw

  @now ~U[2026-12-14 21:00:00Z]

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    BoardActions.start_board()
  end

  # Scenario: An issue closed in Build stops its Engineer

  defgiven ~r/^a Card in Build whose Engineer runs\z/, _, %{card: card} do
    in_build(card)
    :ok
  end

  defwhen ~r/^its issue is closed\z/, _, %{card: card} do
    Fake.close(card)
    :ok
  end

  defthen ~r/^Conductor stops the Engineer within one Poller pass\z/, _, %{card: card} do
    pass(@now)
    assert FakeAISession.stops() == [card]
    refute FakeAISession.running?(card)

    {:ok, actions} = StateKeeper.actions_of(card)
    assert %{command: "stop_engineer", reason: reason} = List.last(actions)
    assert reason =~ "the Card's issue is closed"
    :ok
  end

  defthen ~r/^the Card has no session-not-ended Stop after the stop\z/, _, %{card: card} do
    pass(DateTime.add(@now, 60))
    {:ok, stops} = Stops.of_card(card)
    assert for(%{ended_at: nil} = stop <- stops, do: stop) == []
    :ok
  end

  # Scenario: A missed close still stops the Engineer

  defgiven ~r/^a Card whose issue was closed while Conductor was down\z/, _, %{card: card} do
    in_build(card)
    :ok = Supervisor.terminate_child(Conductor.WorkSupervisor, StateKeeper)
    Fake.close(card)
    :ok
  end

  defwhen ~r/^Conductor starts and its Poller runs\z/, _, _context do
    {:ok, _pid} = Supervisor.restart_child(Conductor.WorkSupervisor, StateKeeper)
    pass(@now)
    :ok
  end

  defthen ~r/^Conductor stops the Card's Engineer\z/, _, %{card: card} do
    assert FakeAISession.stops() == [card]
    refute FakeAISession.running?(card)
    :ok
  end

  # Scenario: Stops and stopping agree

  defgiven ~r/^any Card state\z/, _, _context do
    # conductor#541: the law holds for each Card that the StateKeeper holds. The Stops of an unheld Card are
    # card conductor#542, and its Engineer ends only after the Board Sensor reads it.
    states =
      for held? <- [true],
          column <- [:none, nil, "Draft", "Build", "Review", "Done"],
          stage <- [:draft, :build, :review, :done],
          issue <- ["open", "closed", nil],
          engineer? <- [true, false],
          hook <- [nil, "Stop", "UserPromptSubmit"],
          # conductor#491: the Stop starts once the stop_engineer that the pass picks is done.
          do: %{
            held?: held?,
            column: column,
            stage: stage,
            issue: issue,
            engineer?: engineer?,
            hook: hook,
            ending?: true
          }

    {:ok, %{states: states}}
  end

  defwhen ~r/^the Stops rule gives session-not-ended\z/, _, %{states: states} do
    ended = for state <- states, WorkLaw.cause(state) == "session-not-ended", do: state
    assert ended != []
    {:ok, %{ended: ended}}
  end

  defthen ~r/^the CommandPicker picks stop_engineer for that Card\z/,
          _,
          %{states: states, ended: ended} do
    for state <- states do
      assert WorkLaw.stops?(state) == state in ended, inspect(state)
    end

    :ok
  end

  # A Card in Build whose Engineer runs: the Owner's drag into Build, and a pass that starts its Engineer.
  defp in_build(card) do
    drag_into_build(card)
    pass(DateTime.add(@now, -60))
    assert FakeAISession.running?(card)
  end

  # One Poller pass at `now`: the board reconcile, the Engineers Sensor and the Clock, then each Command it picked.
  defp pass(now) do
    :ok = Board.read_all()
    StopsPass.run(now)
    Oban.drain_queue(queue: :default)
    :ok
  end
end
