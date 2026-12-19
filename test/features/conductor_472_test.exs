defmodule Conductor.Features.Conductor472Test do
  # dendral/conductor#472: while an Engineer starts on a Card, the Card has no Stop, so a `no-reason` Stop means a Card
  # that waits on nothing known. An Engineer that sends no hook within the start budget gives the Stop
  # `engineer-not-started`. The start budget runs from the insert time of the start job in Oban's jobs table
  # (conductor#533).
  # The scenarios run as the tests of conductor#359 do: the Owner drags each Card into Build on the test GitHost
  # (test/support/adapters/git_host/fake.ex), and each Poller pass runs the Engineers Sensor and the Clock at a fixed
  # time. A pass that runs no Command keeps the start of an Engineer in ObanUniqueJob, as a start that still runs does.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper, the test GitHost and the test Engineer are named processes.
  use Cabbage.Feature, async: false, file: "conductor-472.feature"

  import Conductor.BoardActions, only: [drag_into_build: 1, reconcile: 0]
  import Conductor.Test.APIRequests, only: [save_settings: 2]
  import Phoenix.ConnTest

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.BoardActions
  alias Conductor.Core.Stops, as: Rules
  alias Conductor.FakeAISession
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.StartJobs
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.StateKeeper.Stops
  alias Conductor.Runtime.Storage.Stop

  # Tue 2026-12-15, 5:00 PM EST.
  @t0 ~U[2026-12-15 22:00:00Z]

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    {:ok, board} = BoardActions.start_board()

    # Each scenario starts with a new StateKeeper: it knows no start of an Engineer yet.
    :ok = Supervisor.terminate_child(Conductor.WorkSupervisor, StateKeeper)
    {:ok, _pid} = Supervisor.restart_child(Conductor.WorkSupervisor, StateKeeper)

    Map.put(board, :conn, build_conn())
  end

  # Scenario: The queue releases a Card

  defgiven ~r/^a Card leaves the Build queue\z/, _, %{conn: conn, card: first} do
    _saved = save_settings(conn, %{"max_running_cards" => 1})
    drag_into_build(first)
    pass(0)
    second = new_card()
    drag_into_build(second)
    pass(60)
    assert [%Stop{cause: "engineer-waiting", ended_at: nil}] = stops(second)

    # The first Card leaves Build, so Conductor ends its Engineer, and the next pass keeps the start of the second.
    Fake.move(first, nil)
    reconcile()
    StopsPass.run(at(120))
    refute second in FakeAISession.starts()
    {:ok, %{second: second}}
  end

  # The start still runs: no Engineers Fact names the session, and no hook came.
  defwhen ~r/^Conductor starts its Engineer and no hook has come yet\z/, _, _context do
    StopsPass.run(at(125))
    :ok
  end

  defthen ~r/^the Card has no Stop\z/, _, %{second: second} do
    assert [%Stop{cause: "engineer-waiting", ended_at: %DateTime{}}] = stops(second)

    # The start ran: the Engineers Fact names the session, which sent no hook yet.
    run_commands()
    StopsPass.run(at(130))
    assert FakeAISession.running?(second)
    StopsPass.run(at(240))
    assert [%Stop{cause: "engineer-waiting"}] = stops(second)
    :ok
  end

  # Scenario: The Engineer never sends a hook

  defgiven ~r/^a Card whose Engineer started 10 minutes ago\z/, _, %{card: card} do
    drag_into_build(card)
    # The start budget runs from the time that Oban queued the start (conductor#533).
    :ok = StartJobs.queued_at(card, at(0))
    StopsPass.run(at(0))
    assert FakeAISession.running?(card)
    :ok
  end

  defwhen ~r/^no hook of its session has come\z/, _, %{card: card} do
    StopsPass.run(at(4 * 60))
    assert stops(card) == []
    StopsPass.run(at(10 * 60))
    :ok
  end

  defthen ~r/^the Card has a Stop that says the Engineer did not start\z/, _, %{card: card} do
    # The Stop starts at the end of the start budget, 5 minutes after Oban queued the start (conductor#533).
    assert [%Stop{cause: "engineer-not-started", ended_at: nil, began_at: began_at}] = stops(card)
    assert began_at == at(5 * 60)
    assert Rules.words("engineer-not-started") == "Engineer did not start"
    :ok
  end

  defp new_card do
    card = "conductor##{System.unique_integer([:positive])}"
    Fake.add_card(card)
    card
  end

  defp at(seconds), do: DateTime.add(@t0, seconds)

  # A pass of the Poller that runs the Commands it picked, as the tests of conductor#359 do.
  defp pass(seconds) do
    StopsPass.run(at(seconds))
    run_commands()
  end

  defp run_commands do
    Oban.drain_queue(queue: :default)
    :ok
  end

  defp stops(card) do
    {:ok, stops} = Stops.of_card(card)
    stops
  end
end
