defmodule Conductor.Runtime.Deploy.FailuresTest do
  @moduledoc """
  The failures of Deploy (conductor#40): each one keeps the working copy, stops a standby, or stops the work. Each
  test runs the real Lock, Check and Standby on a Deploy home in a temporary folder (test/support/deploy_world.ex).
  """

  # Not async: the tests change the Deploy config, and start the named Lock and Check.
  use ExUnit.Case, async: false

  alias Conductor.Adapters.Shell
  alias Conductor.DataCase
  alias Conductor.DeployWorld
  alias Conductor.Runtime.Deploy
  alias Conductor.Runtime.Deploy.Check
  alias Conductor.Runtime.Deploy.Copy
  alias Conductor.Runtime.Deploy.Decision
  alias Conductor.Runtime.Deploy.Failed
  alias Conductor.Runtime.Deploy.Standby
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Test.APIRequests
  alias ExUnit.CaptureLog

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

  # The process id of the standby, once the check knows it. The standby writes its pid file before the check gets the
  # result of the start, and a stop of the work in between finds no standby to stop. The copy starts the check after it
  # takes the lock, so at first the check can be absent (conductor#433).
  defp standby(world) do
    DeployWorld.eventually(
      fn ->
        check = Process.whereis(Check)
        check && match?(%{job: %{pid: pid}} when is_integer(pid), :sys.get_state(check))
      end,
      "no standby started"
    )

    DeployWorld.eventually(
      fn -> DeployWorld.copy_pid(world.home, "green") end,
      "the standby wrote no pid"
    )

    DeployWorld.copy_pid(world.home, "green")
  end

  # The two parts of a Deploy job, as the check runs them; a standby that did not pass is stopped. A failed build gives
  # `{:error, step, why}`, a failed smoke test `{:error, why}`, and one whose time ran out `:late` for `:error`.
  defp deploy(copy, commit) do
    with {:ok, pid} <- Standby.start(copy, commit, fn -> false end),
         {kind, _why} = error when kind in [:error, :late] <-
           Standby.smoke(copy, commit, pid, fn -> false end) do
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
      |> Kernel.--(
        ~w(blue green repo lock green.pid green.database green.secret green.env green.found) ++
          ~w(green.build-release green.server-release)
      )
      |> Enum.sort()

  defp failed(world), do: Path.join(world.home, "deploy-failed")

  # The failed Deploy that the failed-commit file names (conductor#213).
  defp read_failed(world), do: Decision.read_failed(File.read!(failed(world)))

  # A failed-commit file that names a build of `commit` that failed.
  defp failed_text(commit) do
    failed = %{commit: commit, step: "build", kind: :failed, tries: 1, at: nil}
    Decision.failed_text(Map.merge(failed, %{error: "why", log_tail: ""}), 2_000)
  end

  # The items of the TechLead's to-do list for a failed Deploy (conductor#213).
  defp deploy_items do
    {:ok, items} = StateKeeper.to_do(:tech_lead)
    for %{cause: "deploy-failed"} = item <- items, do: item
  end

  describe "the check" do
    test "with no answer of the StateKeeper, the check deploys nothing, and says why", %{
      tmp_dir: tmp
    } do
      # No Poller pass of the check meets the stopped StateKeeper.
      blue(tmp, every: 600_000)
      start_copy()
      holding()

      :ok = Supervisor.terminate_child(Conductor.WorkSupervisor, StateKeeper)

      on_exit(fn ->
        _running = Supervisor.restart_child(Conductor.WorkSupervisor, StateKeeper)
      end)

      assert {:error, "the StateKeeper did not answer: " <> _} = Check.check()
      assert %{job: nil} = :sys.get_state(Check)
      {:ok, _pid} = Supervisor.restart_child(Conductor.WorkSupervisor, StateKeeper)
    end

    # The rule of conductor#777: Conductor deploys only a master commit whose CI passed.
    test "a commit of master with a running, a red or no CI is not deployed, and a green one is",
         %{
           tmp_dir: tmp
         } do
      world = blue(tmp, every: 600_000)
      start_copy()
      holding()
      b = DeployWorld.commit(world, "b.txt", "pending")

      for ci <- ["pending", "failure", nil] do
        DeployWorld.ci(world, b, ci)
        assert Check.check() == :idle
      end

      c = DeployWorld.commit(world, "c.txt", "failure")
      assert Check.check() == :idle
      DeployWorld.ci(world, b, "success")
      assert Check.check() == {:deploy, b}
      assert c != b
    end

    test "a Deploy job that crashes is a failed Deploy, and the working copy keeps the lock", %{
      tmp_dir: tmp
    } do
      # A build step of the config that is not text: the job raises when it runs it.
      world = blue(tmp, build: [["git", 42]])
      start_copy()
      b = DeployWorld.commit(world, "b.txt")
      DeployWorld.eventually(fn -> File.exists?(failed(world)) end, "no Deploy failed")

      assert %{commit: ^b, step: "the Deploy job", error: why} = read_failed(world)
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

      assert %{
               commit: ^b,
               step: "smoke test",
               error: "the standby exited after its smoke test passed"
             } =
               read_failed(world)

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

      pid = standby(world)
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

      pid = standby(world)

      # The stop sends KILL and returns. Under CI load, the kernel can end the standby a moment later. A process cannot
      # ignore KILL, so the test waits for its end.
      stop_supervised!(Deploy.Supervisor)

      DeployWorld.eventually(
        fn -> not Shell.alive?(pid) end,
        "the standby still runs after the stop"
      )
    end

    test "a message that the check does not expect is logged, and the check goes on", %{
      tmp_dir: tmp
    } do
      blue(tmp)
      start_copy()
      holding()
      check = Process.whereis(Check)

      log =
        CaptureLog.capture_log(fn ->
          send(check, {:EXIT, :erlang.list_to_port(~c"#Port<0.1>"), :killed})
          :sys.get_state(Check)
        end)

      assert log =~ "the check ignores a message it does not expect"
      assert Process.whereis(Check) == check
    end
  end

  describe "the failed-commit file (conductor#213)" do
    test "a Deploy that fails before its copy has a build log records an empty log tail", %{
      tmp_dir: tmp
    } do
      world = blue(tmp)
      refute File.exists?(Copy.build_log("green"))

      Failed.record("green", "abc", "checkout", "git checkout failed with exit 128")

      assert %{commit: "abc", step: "checkout", log_tail: ""} = read_failed(world)
    end

    test "a Deploy that passes after a failed one deletes the file, and the TechLead's list holds no item for it",
         %{tmp_dir: tmp} = tags do
      # The StateKeeper reads the database for the to-do list, so the test shares its sandbox with it.
      DataCase.setup_sandbox(tags)
      world = blue(tmp)
      start_copy()
      holding()

      DeployWorld.commit(world, "BUILD_FAILS")
      DeployWorld.eventually(fn -> deploy_items() != [] end, "no item for the failed Deploy")

      # The next commit builds again, so its Deploy passes and Blue hands over the lock.
      DeployWorld.remove(world, "BUILD_FAILS")
      assert_receive {:stopped, 0}, 10_000

      refute File.exists?(failed(world))
      assert deploy_items() == []
    end

    test "a failed-commit file that cannot be read is logged, and the StateKeeper keeps the last failed Deploy",
         %{tmp_dir: tmp} = tags do
      DataCase.setup_sandbox(tags)
      world = blue(tmp)
      File.write!(failed(world), failed_text("abc"))
      assert %{commit: "abc"} = Failed.report()

      # A folder in place of the file: File.read/1 gives :eisdir.
      File.rm!(failed(world))
      File.mkdir!(failed(world))

      log = CaptureLog.capture_log(fn -> assert Failed.report() == nil end)
      assert log =~ "the failed-commit file was not read: :eisdir"
      assert [%{commit: "abc"}] = deploy_items()
    end

    test "a StateKeeper that does not answer gets no failed Deploy, and the check logs it",
         %{tmp_dir: tmp} = tags do
      # The StateKeeper reads the database when it starts, so the test shares its sandbox with it.
      DataCase.setup_sandbox(tags)
      world = blue(tmp)
      File.write!(failed(world), failed_text("abc"))

      # The StateKeeper of the test app runs under the work's Supervisor; the test starts it again after.
      :ok = Supervisor.terminate_child(Conductor.WorkSupervisor, StateKeeper)

      try do
        log = CaptureLog.capture_log(fn -> assert %{commit: "abc"} = Failed.report() end)
        assert log =~ "the StateKeeper did not take the failed Deploy"
      after
        {:ok, _pid} = Supervisor.restart_child(Conductor.WorkSupervisor, StateKeeper)
      end
    end
  end

  describe "the tries of a commit that ran out of time (conductor#783)" do
    # The StateKeeper gives the time, and writes the Stops at each Clock Fact.
    setup tags do
      DataCase.setup_sandbox(tags)
      APIRequests.clock_fact()
    end

    test "the count of the tries stays after a restart of Conductor", %{tmp_dir: tmp} do
      world = blue(tmp, build: [["sleep", "30"]], build_secs: 3)
      start_copy()
      b = DeployWorld.commit(world, "b.txt")
      DeployWorld.eventually(fn -> File.exists?(failed(world)) end, "no Deploy failed")
      DeployWorld.eventually(fn -> read_failed(world).at != nil end, "the wait did not start")
      assert %{commit: ^b, kind: :out_of_time, tries: 1} = read_failed(world)

      stop_supervised!(Deploy.Supervisor)
      DeployWorld.pass_ten_minutes()
      start_copy()

      DeployWorld.eventually(fn -> read_failed(world).tries == 2 end, "no second try")
      assert %{commit: ^b, kind: :out_of_time} = read_failed(world)
    end

    test "a smoke test that gave no result in time is out of time, and waits for its next try", %{
      tmp_dir: tmp
    } do
      server = ["sh", "-c", "echo $$ > ../green.pid; exec sleep 30"]
      world = blue(tmp, server: server, smoke_secs: 1)
      start_copy()
      DeployWorld.commit(world, "b.txt")
      DeployWorld.eventually(fn -> File.exists?(failed(world)) end, "no Deploy failed")

      assert %{step: "smoke test", kind: :out_of_time, tries: 1, error: why} = read_failed(world)

      assert why =~
               ~r/\Athe smoke test did not end in 1 s; the load of the workstation was [\d.]+\z/

      assert Check.check() == :skip
    end

    test "the wait starts at the first time of the StateKeeper, which the file keeps", %{
      tmp_dir: tmp
    } do
      world = blue(tmp)
      Failed.record("green", "abc", "build", "late", :out_of_time)

      # The StateKeeper of the test app runs under the work's Supervisor; the test starts it again after.
      :ok = Supervisor.terminate_child(Conductor.WorkSupervisor, StateKeeper)

      try do
        assert Failed.report() == %{commit: "abc", kind: :out_of_time, tries: 1, waited: 0}
      after
        {:ok, _pid} = Supervisor.restart_child(Conductor.WorkSupervisor, StateKeeper)
      end

      # A StateKeeper that started again has no time before its first Clock Fact.
      assert %{waited: 0} = Failed.report()
      assert read_failed(world).at == nil

      APIRequests.clock_fact()
      assert %{waited: 0} = Failed.report()
      assert is_integer(read_failed(world).at)
      DeployWorld.pass_ten_minutes()
      assert %{waited: 600} = Failed.report()
    end

    test "a new commit counts its tries from one", %{tmp_dir: tmp} do
      world = blue(tmp)
      for _try <- 1..2, do: Failed.record("green", "abc", "build", "late", :out_of_time)
      assert %{commit: "abc", tries: 2} = read_failed(world)

      Failed.record("green", "def", "build", "late", :out_of_time)
      assert %{commit: "def", tries: 1} = read_failed(world)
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
      # The deadline counts whole seconds, so 1 s can leave less than the checkout needs on a slow CI runner.
      world = blue(tmp, build: [["sleep", "30"]], build_secs: 3)
      b = DeployWorld.commit(world, "b.txt")

      assert deploy("green", b) ==
               {:late, "build", "the build took longer than 3 s (at sleep 30)"}
    end

    test "a migration that fails stops the Deploy before the standby starts, and names its step",
         %{
           tmp_dir: tmp
         } do
      world = blue(tmp)
      b = DeployWorld.commit(world, "MIGRATE_FAILS")

      assert {:error, "migrate", why} = deploy("green", b)
      assert why =~ ~r/deploy\/migrate failed with exit 1\z/

      # The output of the step is in the build log, whose end the failed-commit file keeps (conductor#213).
      assert File.read!(Copy.build_log("green")) =~ "** (Exqlite.Error)"
      assert DeployWorld.copy_pid(world.home, "green") == nil
    end

    test "a standby that runs but writes no smoke result in time is stopped", %{tmp_dir: tmp} do
      world =
        blue(tmp, server: ["sh", "-c", "echo $$ > ../green.pid; exec sleep 30"], smoke_secs: 1)

      b = DeployWorld.commit(world, "b.txt")

      assert deploy("green", b) == {:late, "the smoke test did not end in 1 s"}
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
      assert {:error, "build", why} = deploy("green", third)
      assert why =~ "build failed with exit 1"
      refute File.read!(Copy.build_log("green")) =~ second
      assert deploy_files(world) == ["build-green.log"]
    end

    test "a build that writes more than log_bytes keeps the end of its output (conductor#215)", %{
      tmp_dir: tmp
    } do
      # 300 bytes of output and the error, over a build log of 100 bytes.
      build = [["sh", "-c", "printf '%0300d' 0; echo; echo the error; exit 1"]]
      world = blue(tmp, build: build, log_bytes: 100)
      c = DeployWorld.commit(world, "c.txt")

      assert {:error, "build", _why} = deploy("green", c)
      log = File.read!(Copy.build_log("green"))
      assert byte_size(log) == 100
      assert String.ends_with?(log, "0\nthe error\n")
      assert deploy_files(world) == ["build-green.log"]
    end
  end
end
