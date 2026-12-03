defmodule Conductor.Runtime.Deploy.FailuresTest do
  @moduledoc """
  The failures of Deploy (conductor#40): each one keeps the working copy, stops a standby, or stops the work. Each
  test runs the real Lock, Check and Standby on a Deploy home in a temporary folder (test/support/deploy_world.ex).
  """

  # Not async: the tests change the Deploy config, and start the named Lock and Check.
  use ExUnit.Case, async: false

  alias Conductor.Adapters.Shell
  alias Conductor.DeployWorld
  alias Conductor.Runtime.Deploy
  alias Conductor.Runtime.Deploy.Check
  alias Conductor.Runtime.Deploy.Standby

  @moduletag :tmp_dir

  # A copy of this VM with the work `work`; its stop tells the test.
  defp start_copy(work \\ []) do
    test = self()
    start_supervised!(Deploy.Supervisor.child_spec(work: work, stop: &send(test, {:stopped, &1})))
  end

  defp blue(tmp, more \\ []) do
    world = DeployWorld.home(tmp)
    DeployWorld.configure(world, "blue", more)
    world
  end

  describe "the check" do
    test "a master that cannot be read deploys nothing, and says why", %{tmp_dir: tmp} do
      world = blue(tmp)
      start_copy()

      DeployWorld.eventually(
        fn -> DeployWorld.lock_status() == :holding end,
        "Blue holds no lock"
      )

      {_out, 0} =
        System.cmd("git", ~w(-C blue remote set-url origin /no/such/remote), cd: world.home)

      assert {:error, "git ls-remote " <> _} = Check.check()
      assert %{job: nil} = :sys.get_state(Check)
    end

    test "a Deploy job that crashes is a failed Deploy, and the working copy keeps the lock", %{
      tmp_dir: tmp
    } do
      # A build step of the config that is not text: the job raises when it runs it.
      world = blue(tmp, build: [["git", 42]])
      start_copy()
      b = DeployWorld.commit(world, "b.txt")
      failed = Path.join(world.home, "deploy-failed")
      DeployWorld.eventually(fn -> File.exists?(failed) end, "no Deploy failed")

      assert [^b, why] = String.split(File.read!(failed), "\n", parts: 2)
      assert why =~ "the Deploy job crashed"
      assert DeployWorld.lock_status() == :holding
    end

    test "a copy knows the commit that failed its last Deploy when it starts", %{tmp_dir: tmp} do
      world = blue(tmp)
      File.write!(Path.join(world.home, "deploy-failed"), "abc\nmix compile failed\n")
      start_copy()

      DeployWorld.eventually(
        fn -> DeployWorld.lock_status() == :holding end,
        "Blue holds no lock"
      )

      assert %{failed: "abc"} = :sys.get_state(Check)
    end
  end

  describe "the lock" do
    test "a flock that ends while the copy holds the lock stops the work, and the copy takes the lock again",
         %{tmp_dir: tmp} do
      test = self()
      blue(tmp)

      start_copy([
        %{id: :work, start: {Agent, :start_link, [fn -> send(test, {:work, self()}) end]}}
      ])

      assert_receive {:work, first}, 5_000
      %{holder: holder} = :sys.get_state(Deploy.Lock)
      {:os_pid, pid} = Port.info(holder, :os_pid)
      System.cmd("sh", ["-c", "kill -TERM $(cat /proc/#{pid}/task/*/children) #{pid}"])

      assert_receive {:work, second}, 5_000
      assert second != first
      refute Process.alive?(first)
      DeployWorld.eventually(fn -> DeployWorld.lock_status() == :holding end, "no lock again")
    end

    test "a standby that fails its smoke test takes no lock and exits", %{tmp_dir: tmp} do
      {:ok, socket} = :gen_tcp.listen(0, ip: {127, 0, 0, 1})
      {:ok, port} = :inet.port(socket)
      :gen_tcp.close(socket)
      blue(tmp, standby: "abc", ports: %{"blue" => port, "green" => 1}, smoke_secs: 0)
      test = self()

      start_copy([
        %{id: :work, start: {Agent, :start_link, [fn -> send(test, :work_started) end]}}
      ])

      assert_receive {:stopped, 1}, 5_000
      assert DeployWorld.lock_status() == :failed
      refute_received :work_started
    end

    test "a lock folder that others may open is refused, and the copy holds nothing", %{
      tmp_dir: tmp
    } do
      world = blue(tmp)
      File.mkdir_p!(Path.join(world.home, "lock"))
      File.chmod!(Path.join(world.home, "lock"), 0o755)
      test = self()

      start_copy([
        %{id: :work, start: {Agent, :start_link, [fn -> send(test, :work_started) end]}}
      ])

      refute_receive :work_started, 300
      assert DeployWorld.lock_status() == :waiting
      refute DeployWorld.held?(world)
    end
  end

  describe "the Deploy job" do
    test "a build that takes too long fails and names its step", %{tmp_dir: tmp} do
      world = blue(tmp, build: [["sleep", "5"]], build_secs: 1)
      b = DeployWorld.commit(world, "b.txt")

      assert Standby.deploy("green", b) == {:error, "the build took longer than 1 s (at sleep 5)"}
    end

    test "a standby that runs but writes no smoke result in time is stopped", %{tmp_dir: tmp} do
      world =
        blue(tmp, server: ["sh", "-c", "echo $$ > ../green.pid; exec sleep 30"], smoke_secs: 1)

      b = DeployWorld.commit(world, "b.txt")

      assert Standby.deploy("green", b) == {:error, "the smoke test did not end in 1 s"}
      refute Shell.alive?(DeployWorld.copy_pid(world.home, "green"))
    end

    test "a standby that exits before its smoke result fails", %{tmp_dir: tmp} do
      world = blue(tmp, server: ["true"])
      b = DeployWorld.commit(world, "b.txt")

      assert Standby.deploy("green", b) ==
               {:error, "the standby exited before its smoke test ended"}
    end
  end
end
