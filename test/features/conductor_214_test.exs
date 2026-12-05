defmodule Conductor.Features.Conductor214Test do
  # dendral/conductor#214: a newer master commit stops a Deploy that still runs, and Conductor deploys the newest
  # commit. Each scenario has its own Deploy home in a temporary folder (test/support/deploy_world.ex), as the tests
  # of conductor#40 do: the real Lock and Check of a copy run in this VM, and the stand-ins of config/test.exs build
  # and start the other copy. The stand-in build waits for the file <home>/go when the commit holds BUILD_WAITS.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the tests change the Deploy config, and start the named Lock and Check.
  use Cabbage.Feature, async: false, file: "conductor-214.feature"

  alias Conductor.Adapters.Shell
  alias Conductor.DeployWorld
  alias Conductor.Runtime.Deploy
  alias Conductor.Runtime.Deploy.Check
  alias Conductor.Runtime.Deploy.Lock
  alias Conductor.Runtime.Deploy.Tester

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    tmp = Path.join(System.tmp_dir!(), "conductor-214-#{System.unique_integer([:positive])}")
    File.mkdir_p!(tmp)
    on_exit(fn -> File.rm_rf!(tmp) end)
    {:ok, %{tmp: tmp}}
  end

  # This VM is the copy `copy`: it holds the lock and runs the check of Deploy; its stop tells the test.
  defp start_copy(world, copy) do
    test = self()
    DeployWorld.configure(world, copy)
    start_supervised!(Deploy.Supervisor.child_spec(work: [], stop: &send(test, {:stopped, &1})))

    DeployWorld.eventually(
      fn -> DeployWorld.lock_status() == :holding end,
      "#{copy} holds no lock"
    )
  end

  # Scenario: Master moves during a build

  defgiven ~r/^a Deploy that builds commit A in the standby copy\z/, _, %{tmp: tmp} do
    world = DeployWorld.home(tmp)
    start_copy(world, "blue")
    # The build of A waits; a migration of A would write <home>/green.migrated.
    a = DeployWorld.commit(world, ["BUILD_WAITS", "MIGRATION"])

    DeployWorld.eventually(
      fn -> match?(%{job: %{commit: ^a}}, :sys.get_state(Check)) end,
      "no Deploy of A"
    )

    {:ok, %{world: world, a: a}}
  end

  defwhen ~r/^master moves to commit B before the smoke test ends\z/, _, %{world: world} do
    b = DeployWorld.remove(world, ["BUILD_WAITS", "MIGRATION"])

    DeployWorld.eventually(
      fn -> :sys.get_state(Check).master == b end,
      "the check did not read B"
    )

    # The build of A ends now; the Deploy of A stops before its next step.
    File.write!(Path.join(world.home, "go"), "")
    {:ok, %{b: b}}
  end

  defthen ~r/^Conductor stops the Deploy of A, keeps the working copy, and starts a Deploy of B\z/,
          _,
          %{world: world, b: b} do
    DeployWorld.eventually(
      fn -> DeployWorld.lock_line(world) == "green #{b}" end,
      "Green holds no lock at B"
    )

    assert Shell.head(Path.join(world.home, "green")) == {:ok, b}

    # The Deploy of A stopped after its build: its migration never ran, and it is no failed Deploy.
    refute File.exists?(Path.join(world.home, "green.migrated"))
    refute File.exists?(Path.join(world.home, "deploy-failed"))
    # Blue kept the work until the Deploy of B passed, and handed the lock over once.
    assert_received {:stopped, 0}
    refute_received {:stopped, _code}
    assert File.read!(Path.join(world.home, "build-green.log")) =~ ~r/\ADeploy of #{b} in green/
  end

  # Scenario: Master moves after the hand-over starts

  # The hand-over starts when the check asks the Lock to hand over, and ends when this VM stops (`{:stopped, 0}`). The
  # test suspends the Lock, so the hand-over stays started while master moves: the Lock stops the work only on resume.
  defgiven ~r/^a Deploy of commit A whose hand-over has started\z/, _, %{tmp: tmp} do
    world = DeployWorld.home(tmp)
    start_copy(world, "blue")
    :sys.suspend(Lock)
    on_exit(fn -> if Process.whereis(Lock), do: :sys.resume(Lock) end)
    a = DeployWorld.commit(world, "a.txt")

    # The standby of A passed its smoke test, and the check asked the Lock to hand over.
    DeployWorld.eventually(
      fn ->
        match?(%{commit: ^a, result: :ok}, Tester.read("green")) and
          :sys.get_state(Check).job == nil
      end,
      "the check did not hand over at A"
    )

    refute_received {:stopped, _code}
    {:ok, %{world: world, a: a}}
  end

  defwhen ~r/^master moves to commit B\z/, _, %{world: world} do
    b = DeployWorld.commit(world, "b.txt")
    # The Poller's next check of Blue reads master during the hand-over.
    {:ok, %{b: b, decision: Check.check()}}
  end

  defthen ~r/^the hand-over of A ends, and a Deploy of B follows\z/, _, %{
    world: world,
    a: a,
    b: b,
    decision: decision
  } do
    # Blue starts no Deploy of B in Green, the copy that takes the lock.
    assert decision == :skip
    assert Shell.head(Path.join(world.home, "green")) == {:ok, a}

    # The hand-over of A ends: Blue stops, and the standby of A takes the lock, though master moved.
    :sys.resume(Lock)
    assert_receive {:stopped, 0}, 20_000

    DeployWorld.eventually(
      fn -> DeployWorld.lock_line(world) == "green #{a}" end,
      "Green holds no lock at A"
    )

    # Green at A is now the working copy, as this VM. The stand-in of Green ends, and this VM starts as Green.
    Shell.stop(DeployWorld.copy_pid(world.home, "green"))
    stop_supervised!(Deploy.Supervisor)
    start_copy(world, "green")

    # Green's check reads master at B, and deploys B in Blue.
    DeployWorld.eventually(
      fn -> DeployWorld.lock_line(world) == "blue #{b}" end,
      "Blue holds no lock at B"
    )

    assert Shell.head(Path.join(world.home, "blue")) == {:ok, b}
    assert_received {:stopped, 0}
  end
end
