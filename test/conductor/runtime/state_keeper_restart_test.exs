defmodule Conductor.Runtime.StateKeeperRestartTest do
  # conductor#336: CI run 19304 lost the whole app partway through the suite. A StateKeeper that crashed while no test
  # owned the sandbox crashed again at each restart, in its first read of the `card_states` table, so the supervisors
  # reached their max restarts and the Repo stopped. Each later test then failed in its setup.
  # Not async, and no sandbox owner on purpose: the StateKeeper restarts as it does between two tests.
  use ExUnit.Case, async: false

  alias Conductor.Runtime.StateKeeper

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
end
