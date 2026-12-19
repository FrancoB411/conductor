defmodule Conductor.Runtime.Deploy.RollBackTest do
  @moduledoc """
  The watch time of RollBack (conductor#211): a new copy that runs past it is good, so its later exit starts no
  RollBack; and a new copy checks master first after the watch time, so no Deploy changes the folder that the old copy
  still runs from.
  Each test runs on a Deploy home in a temporary folder (test/support/deploy_world.ex).
  """

  # Not async: the tests change the Deploy config, and start the named Lock and Check.
  use ExUnit.Case, async: false

  alias Conductor.Adapters.Shell
  alias Conductor.DeployWorld
  alias Conductor.Runtime.Deploy
  alias Conductor.Runtime.Deploy.Lock

  @moduletag :tmp_dir

  test "a new copy that runs past the watch time and exits later starts no RollBack", %{
    tmp_dir: tmp
  } do
    world = DeployWorld.home(tmp)
    test = self()
    DeployWorld.configure(world, "green", watch_secs: 1)
    start_supervised!(Deploy.Supervisor.child_spec(work: [], stop: &send(test, {:stopped, &1})))
    b = DeployWorld.commit(world, "b.txt")

    DeployWorld.eventually(
      fn -> DeployWorld.lock_line(world) == "blue #{b}" end,
      "Blue holds no lock at B"
    )

    # The watch time passes with Blue at work: Green exits.
    assert_receive {:stopped, 0}, 10_000
    assert DeployWorld.lock_status() == :released

    # Blue exits later: Green takes no lock, and records no failure.
    Shell.stop(DeployWorld.copy_pid(world.home, "blue"))
    :ok = Lock.take()

    assert DeployWorld.lock_status() == :released

    # The stop returns when Blue's group leader, `flock`, ends. Its child `sleep` holds the lock file a moment longer,
    # so the test waits for that child to end.
    DeployWorld.eventually(
      fn -> not DeployWorld.held?(world) end,
      "A process still holds the lock file after Blue exits"
    )

    assert DeployWorld.lock_status() == :released
    assert DeployWorld.lock_line(world) == "blue #{b}"
    refute File.exists?(Path.join(world.home, "deploy-failed"))
    refute_received {:stopped, _code}
  end

  test "a lock that the old copy cannot take back keeps the watch going, and the old copy takes it when it can",
       %{
         tmp_dir: tmp
       } do
    world = DeployWorld.home(tmp)
    test = self()
    DeployWorld.configure(world, "green", watch_secs: 60)
    start_supervised!(Deploy.Supervisor.child_spec(work: [], stop: &send(test, {:stopped, &1})))

    DeployWorld.eventually(
      fn -> DeployWorld.lock_status() == :holding end,
      "Green holds no lock"
    )

    # Others may open the lock folder, and the lock file is gone, when Blue crashes after the hand-over.
    lock = Path.join(world.home, "lock")
    File.rm!(Path.join(lock, "conductor.lock"))
    File.chmod!(lock, 0o755)
    Lock.hand_over(%{copy: "blue", commit: "bad", pid: ended_pid()})

    # Green refuses the lock folder, keeps watching, and records no failure.
    assert DeployWorld.lock_status() == :watching
    refute DeployWorld.held?(world)
    refute File.exists?(Path.join(world.home, "deploy-failed"))

    # The lock folder is safe again: Green takes the lock back, and records the bad commit.
    File.chmod!(lock, 0o700)
    :ok = Lock.take()

    assert DeployWorld.lock_status() == :holding
    assert File.read!(Path.join(world.home, "deploy-failed")) =~ "bad"
    refute_received {:stopped, _code}
  end

  test "a copy that a Deploy started checks master first after the watch time", %{tmp_dir: tmp} do
    world = DeployWorld.home(tmp)

    # Blue, which a Deploy started at A: the old copy watches it from the free folder for 60 s.
    DeployWorld.configure(world, "blue", standby: world.a, watch_secs: 60)
    assert first_check() == 60_000

    # A copy that `make start` started has no old copy that watches it: it checks master at once.
    DeployWorld.configure(world, "blue", standby: nil, watch_secs: 60)
    assert first_check() == 0
  end

  # The OS pid of a process that ran and ended: a new copy that crashed.
  defp ended_pid do
    port = Port.open({:spawn_executable, System.find_executable("cat")}, [])
    {:os_pid, pid} = Port.info(port, :os_pid)
    Port.close(port)
    DeployWorld.eventually(fn -> not Shell.alive?(pid) end, "cat still runs")
    pid
  end

  # The delay of the first run of the Poller of the check of Deploy, in the child spec of a copy.
  defp first_check do
    %{start: {Supervisor, :start_link, [children, _opts]}} =
      Deploy.Supervisor.child_spec(work: [], stop: fn _code -> :ok end)

    {Lock, %{work: work}} = Enum.find(children, &match?({Lock, _}, &1))

    %{start: {Periodic, :start_link, [opts]}} =
      Enum.find(work, &match?(%{id: :conductor_deploy_check}, &1))

    Keyword.fetch!(opts, :initial_delay)
  end
end
