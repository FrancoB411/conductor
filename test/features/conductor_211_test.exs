defmodule Conductor.Features.Conductor211Test do
  # dendral/conductor#211: Conductor switches back to the old copy when the new copy crashes after it takes the lock
  # (RollBack). Each scenario has its own Deploy home in a temporary folder (test/support/deploy_world.ex), as the
  # tests of conductor#40 do: the real Lock and Check of the old copy, Green, run in this VM, and the stand-ins of
  # config/test.exs build and start the new copy, Blue.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the tests change the Deploy config, and start the named Lock and Check.
  use Cabbage.Feature, async: false, file: "conductor-211.feature"

  alias Conductor.Adapters.Shell
  alias Conductor.DeployWorld
  alias Conductor.Runtime.Deploy
  alias Conductor.Runtime.Deploy.Check
  alias Conductor.Runtime.Deploy.Decision

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    tmp = Path.join(System.tmp_dir!(), "conductor-211-#{System.unique_integer([:positive])}")
    File.mkdir_p!(tmp)
    on_exit(fn -> File.rm_rf!(tmp) end)
    {:ok, %{tmp: tmp}}
  end

  # This VM is the copy `copy`, with the settings `more`: it holds the lock and runs the check of Deploy; its stop
  # tells the test.
  defp start_copy(world, copy, more) do
    test = self()
    DeployWorld.configure(world, copy, more)
    start_supervised!(Deploy.Supervisor.child_spec(work: [], stop: &send(test, {:stopped, &1})))

    DeployWorld.eventually(
      fn -> DeployWorld.lock_status() == :holding end,
      "#{copy} holds no lock"
    )
  end

  # Scenario: The new copy crashes after the hand-over

  defgiven ~r/^Blue took the lock from Green on a new commit\z/, _, %{tmp: tmp} do
    world = DeployWorld.home(tmp)
    start_copy(world, "green", watch_secs: 60)
    b = DeployWorld.commit(world, "b.txt")

    DeployWorld.eventually(
      fn -> DeployWorld.lock_line(world) == "blue #{b}" end,
      "Blue holds no lock at B"
    )

    # Green handed the lock over, and watches Blue: it has not exited.
    assert DeployWorld.lock_status() == :watching
    refute_received {:stopped, _code}
    {:ok, %{world: world, b: b}}
  end

  defwhen ~r/^Blue exits within the watch time\z/, _, %{world: world} do
    Shell.stop(DeployWorld.copy_pid(world.home, "blue"))
    :ok
  end

  defthen ~r/^Green starts again on its last good commit, takes the lock, and writes the bad commit to deploy-failed\z/,
          _,
          %{world: world, b: b} do
    DeployWorld.eventually(
      fn -> DeployWorld.lock_line(world) == "green #{world.a}" end,
      "Green holds no lock at A"
    )

    assert DeployWorld.lock_status() == :holding
    assert DeployWorld.held?(world)
    # Green does the work again: its check of Deploy runs.
    assert Process.whereis(Check)
    assert Shell.head(Path.join(world.home, "green")) == {:ok, world.a}

    failed = Decision.read_failed(File.read!(Path.join(world.home, "deploy-failed")))
    assert %{commit: ^b, step: "after the hand-over"} = failed
    assert failed.error =~ "blue exited"

    # Green never exited, and its check skips B, the commit in deploy-failed.
    refute_received {:stopped, _code}
    assert Check.check() == :skip
    assert :sys.get_state(Check).job == nil
  end

  # Scenario: A bad commit is not tried again

  defgiven ~r/^a commit in deploy-failed\z/, _, %{tmp: tmp} do
    world = DeployWorld.home(tmp)
    b = DeployWorld.commit(world, "b.txt")
    failed = %{commit: b, step: "after the hand-over", kind: :failed, tries: 1}
    failed = Map.merge(failed, %{at: nil, error: "blue exited", log_tail: ""})
    text = Decision.failed_text(failed, 2_000)
    File.mkdir_p!(world.home)
    File.write!(Path.join(world.home, "deploy-failed"), text)
    {:ok, %{world: world, b: b}}
  end

  defwhen ~r/^the working copy reads master at that commit\z/, _, %{world: world} do
    start_copy(world, "green", [])
    {:ok, %{decision: Check.check()}}
  end

  defthen ~r/^it starts no Deploy\z/, _, %{world: world, decision: decision} do
    assert decision == :skip
    assert :sys.get_state(Check).job == nil
    # Blue stays at A: no build ran in it, and no stand-in copy started.
    assert Shell.head(Path.join(world.home, "blue")) == {:ok, world.a}
    refute File.exists?(Path.join(world.home, "build-blue.log"))
    assert DeployWorld.lock_line(world) == "green #{world.a}"
  end
end
