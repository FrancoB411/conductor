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
  alias Conductor.Runtime.Deploy.Copy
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

  defp holding do
    DeployWorld.eventually(
      fn -> DeployWorld.lock_status() == :holding end,
      "the copy holds no lock"
    )
  end

  # The two parts of a Deploy job, as the check runs them; a standby that did not pass is stopped.
  defp deploy(copy, commit) do
    with {:ok, pid} <- Standby.start(copy, commit),
         {:error, _why} = error <- Standby.smoke(copy, commit, pid) do
      Shell.stop(pid)
      error
    end
  end

  # The files of the home that Deploy writes; the stand-in copy writes its pid and database files for the tests.
  # The Deploy files: no folder of the home, no file of the stand-in copy, and not the database.
  defp deploy_files(world),
    do:
      world.home
      |> File.ls!()
      |> Enum.reject(&String.starts_with?(&1, "conductor.db"))
      |> Kernel.--(~w(blue green repo lock green.pid green.database green.secret))
      |> Enum.sort()

  defp failed(world), do: Path.join(world.home, "deploy-failed")

  # Blue takes the lock, and its one migration `migration` fails: the failed-commit file names Blue's commit and
  # holds `why`, no work starts, and Blue lets go of the lock and exits.
  defp failed_migration(tmp, migration, why) do
    world = DeployWorld.home(tmp)

    DeployWorld.configure(world, "blue",
      migrate: [migrations: [{1, migration}], dynamic_repo: world.db, log: false]
    )

    test = self()

    start_copy([
      %{id: :work, start: {Agent, :start_link, [fn -> send(test, :work_started) end]}}
    ])

    assert_receive {:stopped, 1}, 5_000
    assert DeployWorld.lock_status() == :failed
    refute DeployWorld.held?(world)
    refute_received :work_started

    [commit, error] = String.split(File.read!(failed(world)), "\n", parts: 2)
    assert commit == world.a
    assert error =~ "the migrations after the hand-over failed: "
    assert error =~ why
  end

  describe "the check" do
    test "a master that cannot be read deploys nothing, and says why", %{tmp_dir: tmp} do
      world = blue(tmp)
      start_copy()
      holding()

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
      DeployWorld.eventually(fn -> File.exists?(failed(world)) end, "no Deploy failed")

      assert [^b, why] = String.split(File.read!(failed(world)), "\n", parts: 2)
      assert why =~ "the Deploy job crashed"
      assert DeployWorld.lock_status() == :holding
    end

    test "the Owner deletes the failed-commit file, and the next check deploys the commit again",
         %{tmp_dir: tmp} do
      world = blue(tmp)
      start_copy()
      b = DeployWorld.commit(world, "BUILD_FAILS")
      DeployWorld.eventually(fn -> File.exists?(failed(world)) end, "no Deploy failed")
      assert Check.check() == :skip

      # The Deploy Poller also runs the check, so the test does not assert the reply of its own call: whoever
      # calls first starts the second Deploy, and the other caller gets `:skip` (conductor#141).
      File.rm!(failed(world))
      DeployWorld.eventually(fn -> File.exists?(failed(world)) end, "no second Deploy")
      assert [^b, _why] = String.split(File.read!(failed(world)), "\n", parts: 2)
    end

    test "a standby that exits after its smoke test passed takes no lock, and the working copy keeps it",
         %{tmp_dir: tmp} do
      # It writes a passed result, and exits at once.
      server = [
        "sh",
        "-c",
        ~S(printf '%s\nok\n' "$CONDUCTOR_STANDBY" > "../smoke-$CONDUCTOR_COPY")
      ]

      world = blue(tmp, server: server)
      start_copy()
      b = DeployWorld.commit(world, "b.txt")
      DeployWorld.eventually(fn -> File.exists?(failed(world)) end, "no Deploy failed")

      assert File.read!(failed(world)) == "#{b}\nthe standby exited after its smoke test passed\n"
      refute_received {:stopped, _code}
      assert DeployWorld.lock_status() == :holding
    end

    test "a stop of the work during a Deploy stops the standby, so it never takes the lock later",
         %{tmp_dir: tmp} do
      # A standby that runs and writes no smoke result.
      server = ["sh", "-c", "echo $$ > ../green.pid; exec sleep 30"]
      world = blue(tmp, server: server)
      start_copy()
      DeployWorld.commit(world, "b.txt")

      DeployWorld.eventually(
        fn -> DeployWorld.copy_pid(world.home, "green") end,
        "no standby started"
      )

      pid = DeployWorld.copy_pid(world.home, "green")
      assert Shell.alive?(pid)

      stop_supervised!(Deploy.Supervisor)
      refute Shell.alive?(pid)
    end

    test "a stop of the work stops a standby that ignores TERM too", %{tmp_dir: tmp} do
      # The standby ignores TERM: only the KILL of the stop, after 5 s, ends it.
      script = "trap '' TERM; echo $$ > ../green.pid; while :; do sleep 1; done"
      world = blue(tmp, server: ["sh", "-c", script])
      start_copy()
      DeployWorld.commit(world, "b.txt")

      DeployWorld.eventually(
        fn -> DeployWorld.copy_pid(world.home, "green") end,
        "no standby started"
      )

      pid = DeployWorld.copy_pid(world.home, "green")

      stop_supervised!(Deploy.Supervisor)
      refute Shell.alive?(pid)
    end

    test "a message that the check does not expect is logged, and the check goes on", %{
      tmp_dir: tmp
    } do
      blue(tmp)
      start_copy()
      holding()
      check = Process.whereis(Check)

      log =
        ExUnit.CaptureLog.capture_log(fn ->
          send(check, {:EXIT, :erlang.list_to_port(~c"#Port<0.1>"), :killed})
          :sys.get_state(Check)
        end)

      assert log =~ "the check ignores a message it does not expect"
      assert Process.whereis(Check) == check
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
      holding()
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

    test "a copy whose migration raises after it takes the lock records the commit, starts no work and exits",
         %{tmp_dir: tmp} do
      # A migration that cannot run: its module does not exist.
      failed_migration(tmp, Conductor.NoMigration, "Conductor.NoMigration")
    end

    test "a copy whose migration exits after it takes the lock records the commit, starts no work and exits",
         %{tmp_dir: tmp} do
      failed_migration(tmp, Conductor.DeployWorld.ExitingMigration, "the migrations exited")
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

      assert deploy("green", b) == {:error, "the build took longer than 1 s (at sleep 5)"}
    end

    test "a standby that runs but writes no smoke result in time is stopped", %{tmp_dir: tmp} do
      world =
        blue(tmp, server: ["sh", "-c", "echo $$ > ../green.pid; exec sleep 30"], smoke_secs: 1)

      b = DeployWorld.commit(world, "b.txt")

      assert deploy("green", b) == {:error, "the smoke test did not end in 1 s"}
      refute Shell.alive?(DeployWorld.copy_pid(world.home, "green"))
    end

    test "a standby that exits before its smoke result fails", %{tmp_dir: tmp} do
      world = blue(tmp, server: ["true"])
      b = DeployWorld.commit(world, "b.txt")

      assert deploy("green", b) == {:error, "the standby exited before its smoke test ended"}
    end

    test "each Deploy writes its files new, so the home holds one build log and one smoke result for each copy",
         %{tmp_dir: tmp} do
      world = blue(tmp)

      # Each commit keeps the files of the commits before it: two smoke tests fail, then a build fails.
      [first, second] =
        for name <- ~w(SMOKE_FAILS SMOKE_FAILS_AGAIN) do
          sha = DeployWorld.commit(world, name)
          assert {:error, "the smoke test failed: " <> _} = deploy("green", sha)
          sha
        end

      refute File.read!(Copy.build_log("green")) =~ first
      assert File.read!(Copy.build_log("green")) =~ ~r/\ADeploy of #{second} in green/
      assert deploy_files(world) == ["build-green.log", "smoke-green"]

      third = DeployWorld.commit(world, "BUILD_FAILS")
      assert {:error, why} = deploy("green", third)
      assert why =~ "build failed with exit 1"
      refute File.read!(Copy.build_log("green")) =~ second
      assert deploy_files(world) == ["build-green.log"]
    end

    test "a Deploy deletes the old build log of its copy (conductor#110)", %{tmp_dir: tmp} do
      world = blue(tmp)
      File.write!(Copy.old_build_log("green"), "the old server output\n")
      c = DeployWorld.commit(world, "BUILD_FAILS")

      assert {:error, _why} = deploy("green", c)
      refute File.exists?(Copy.old_build_log("green"))
      assert deploy_files(world) == ["build-green.log"]
    end
  end
end
