defmodule Conductor.Adapters.ShellTest do
  @moduledoc """
  The Shell Adapter (lib/conductor/adapters/shell.ex, conductor#40): the OS calls of Deploy, each on a real git, flock
  and shell in a temporary folder.
  """

  use ExUnit.Case, async: true

  alias Conductor.Adapters.Shell

  @moduletag :tmp_dir

  defp git!(dir, args) do
    {out, 0} = System.cmd("git", args, cd: dir, stderr_to_stdout: true)
    String.trim(out)
  end

  describe "git" do
    test "master is the newest commit of origin master, and head is the commit of the clone", %{
      tmp_dir: tmp
    } do
      git!(tmp, ~w(init --quiet --bare --initial-branch=master origin.git))
      git!(tmp, ~w(clone --quiet origin.git work))
      work = Path.join(tmp, "work")
      git!(work, ~w(-c user.name=t -c user.email=t@t commit --quiet --allow-empty -m one))
      git!(work, ~w(push --quiet origin master))
      sha = git!(work, ~w(rev-parse HEAD))

      assert Shell.master(work) == {:ok, sha}
      assert Shell.head(work) == {:ok, sha}
    end

    test "the error of git names no credential of a remote URL", %{tmp_dir: tmp} do
      git!(tmp, ~w(init --quiet work))
      work = Path.join(tmp, "work")
      git!(work, ~w(remote add origin http://conductor:s3cret@127.0.0.1:1/dendral/conductor.git))

      assert {:error, why} = Shell.master(work)
      refute why =~ "s3cret"
    end

    test "a folder with no clone gives the error of git" do
      # Outside this clone: the tmp_dir of ExUnit is inside it.
      tmp = Path.join(System.tmp_dir!(), "shell-test-#{System.unique_integer([:positive])}")
      File.mkdir_p!(tmp)
      on_exit(fn -> File.rm_rf!(tmp) end)
      assert {:error, "git rev-parse HEAD in " <> _} = Shell.head(tmp)
      assert {:error, "git ls-remote " <> _} = Shell.master(tmp)
    end
  end

  describe "run" do
    test "a step that passes gives its output, and one that fails gives its exit code", %{
      tmp_dir: tmp
    } do
      assert Shell.run(["sh", "-c", "echo built"], tmp, [], 5) == {:ok, "built\n"}
      assert Shell.run(["sh", "-c", "echo no; exit 3"], tmp, [], 5) == {:error, 3, "no\n"}
    end

    test "a step gets the env", %{tmp_dir: tmp} do
      assert Shell.run(["sh", "-c", "echo $COPY"], tmp, [{"COPY", "green"}], 5) ==
               {:ok, "green\n"}
    end

    test "a step that runs longer than its time is late", %{tmp_dir: tmp} do
      assert {:error, :late, _out} = Shell.run(["sleep", "5"], tmp, [], 1)
    end
  end

  # The rotate-log.sh processes that write `log`, from /proc: CI's image has no pgrep.
  defp rotators(log) do
    for cmdline <- Path.wildcard("/proc/[0-9]*/cmdline"),
        {:ok, text} <- [File.read(cmdline)],
        args = String.split(text, <<0>>),
        Enum.any?(args, &String.ends_with?(&1, "rotate-log.sh")) and log in args,
        do: cmdline
  end

  # The rotate-log.sh of `log` reads the end of its input once the copy is gone, and exits.
  defp assert_no_rotator(log) do
    gone = fn -> if rotators(log) == [], do: :ok, else: {:error, "rotate-log.sh still runs"} end
    assert :ok = Conductor.Runtime.Poller.wait_until(gone, every: 10, limit: 5_000)
  end

  describe "start and stop" do
    test "a started copy runs in a session of its own until it is stopped, and logs to its file",
         %{tmp_dir: tmp} do
      log = Path.join(tmp, "build-green.log")

      assert {:ok, pid} =
               Shell.start(["sh", "-c", "echo started; exec sleep 30"], tmp, [], log, 1_000)

      check = fn -> if File.read(log) == {:ok, "started\n"}, do: :ok, else: {:error, "no log"} end
      assert :ok = Conductor.Runtime.Poller.wait_until(check, every: 10, limit: 5_000)
      assert Shell.alive?(pid)
      assert [_rotator] = rotators(log)
      # The copy leads its own session, so it outlives the copy that started it.
      assert File.read!("/proc/#{pid}/stat") |> String.split() |> Enum.at(5) ==
               Integer.to_string(pid)

      assert Shell.stop(pid) == :ok
      refute Shell.alive?(pid)
      assert_no_rotator(log)
    end

    test "a copy that ignores TERM is killed", %{tmp_dir: tmp} do
      log = Path.join(tmp, "build-blue.log")
      script = "trap '' TERM; echo ready; while :; do sleep 1; done"
      assert {:ok, pid} = Shell.start(["sh", "-c", script], tmp, [], log, 1_000)

      ready = fn ->
        if File.read(log) == {:ok, "ready\n"}, do: :ok, else: {:error, "not ready"}
      end

      assert :ok = Conductor.Runtime.Poller.wait_until(ready, every: 10, limit: 5_000)

      assert Shell.stop(pid) == :ok
      refute Shell.alive?(pid)
      assert_no_rotator(log)
    end

    test "a copy that ends by itself ends its rotate-log.sh too", %{tmp_dir: tmp} do
      log = Path.join(tmp, "build-green.log")
      assert {:ok, pid} = Shell.start(["sh", "-c", "echo done"], tmp, [], log, 1_000)

      assert_no_rotator(log)
      refute Shell.alive?(pid)
      assert File.read!(log) == "done\n"
    end

    test "build output over the size of the log is cut to its last bytes, so the two logs keep their bound",
         %{tmp_dir: tmp} do
      log = Path.join(tmp, "build-green.log")
      # 33 bytes of build output, over the size of 20 bytes.
      File.write!(log, String.duplicate("0123456789\n", 3))
      assert {:ok, pid} = Shell.start(["sh", "-c", "echo next; exec sleep 30"], tmp, [], log, 20)

      check = fn ->
        if File.read(log) == {:ok, "next\n"}, do: :ok, else: {:error, "no cut"}
      end

      assert :ok = Conductor.Runtime.Poller.wait_until(check, every: 10, limit: 5_000)
      assert File.read!(log <> ".1") == "23456789\n0123456789\n"
      assert Shell.stop(pid) == :ok
    end

    test "the log of a started copy rotates at its size: a line that does not fit moves the log to <log>.1",
         %{tmp_dir: tmp} do
      log = Path.join(tmp, "build-green.log")
      File.write!(log, "built\n")

      # 6 bytes of build output, then 3 lines of 4 bytes fit in 20 bytes; the 4th line rotates the log.
      script = "printf 'aaa\\nbbb\\nccc\\nddd\\n'; exec sleep 30"
      assert {:ok, pid} = Shell.start(["sh", "-c", script], tmp, [], log, 20)

      check = fn ->
        if File.read(log) == {:ok, "ddd\n"}, do: :ok, else: {:error, "no rotation"}
      end

      assert :ok = Conductor.Runtime.Poller.wait_until(check, every: 10, limit: 5_000)
      assert File.read!(log <> ".1") == "built\naaa\nbbb\nccc\n"
      assert Shell.stop(pid) == :ok
      refute Shell.alive?(pid)
    end

    test "a line longer than the size of the log is cut to that size", %{tmp_dir: tmp} do
      log = Path.join(tmp, "build-blue.log")
      script = "printf '%050d\\n' 7; echo next"
      assert {:ok, pid} = Shell.start(["sh", "-c", script], tmp, [], log, 10)

      check = fn ->
        if File.read(log) == {:ok, "next\n"}, do: :ok, else: {:error, "no rotation"}
      end

      assert :ok = Conductor.Runtime.Poller.wait_until(check, every: 10, limit: 5_000)
      assert File.read!(log <> ".1") == String.duplicate("0", 9) <> "\n"
      assert Shell.stop(pid) == :ok
    end

    test "a process that does not run is not alive, and its stop is ok" do
      refute Shell.alive?(999_999_999)
      assert Shell.stop(999_999_999) == :ok
    end
  end

  describe "lock" do
    test "one holder at a time; an unlock frees the lock", %{tmp_dir: tmp} do
      file = Path.join(tmp, "lock/conductor.lock")
      assert {:ok, holder} = Shell.lock(file)
      assert File.stat!(Path.dirname(file)).mode |> Bitwise.band(0o777) == 0o700

      # Another process: flock, as a second copy runs it.
      assert {_out, 1} = System.cmd("flock", ["-n", file, "true"])
      assert Shell.lock(file) == {:error, :held}

      assert Shell.unlock(holder) == :ok

      check = fn ->
        if match?({_, 0}, System.cmd("flock", ["-n", file, "true"])),
          do: :ok,
          else: {:error, :held}
      end

      assert :ok = Conductor.Runtime.Poller.wait_until(check, every: 10, limit: 5_000)
    end

    test "a lock folder that other users may open is refused", %{tmp_dir: tmp} do
      dir = Path.join(tmp, "lock")
      File.mkdir_p!(dir)
      File.chmod!(dir, 0o755)
      assert {:error, why} = Shell.lock(Path.join(dir, "conductor.lock"))
      assert why =~ "has mode 755, not 700"
    end

    test "a lock folder of another user is refused", %{tmp_dir: tmp} do
      # The root folder belongs to root; as root (CI), a folder of the user nobody stands for it.
      dir =
        if File.stat!("/proc/self").uid == 0 do
          dir = Path.join(tmp, "lock")
          File.mkdir_p!(dir)
          File.chmod!(dir, 0o700)
          File.chown!(dir, 65_534)
          dir
        else
          "/"
        end

      assert {:error, why} = Shell.lock(Path.join(dir, "conductor.lock"))
      assert why =~ "not to Conductor's own system user"
    end

    test "a lock file that flock cannot open is an error that names it", %{tmp_dir: tmp} do
      # A link into a folder that does not exist: flock cannot make the file, even as root.
      dir = Path.join(tmp, "lock")
      File.mkdir_p!(dir)
      File.chmod!(dir, 0o700)
      file = Path.join(dir, "conductor.lock")
      File.ln_s!(Path.join(tmp, "no/such/folder/conductor.lock"), file)

      assert {:error, "flock of " <> why} = Shell.lock(file)
      assert why =~ "exited"
    end

    test "the holder hears it when flock ends", %{tmp_dir: tmp} do
      assert {:ok, holder} = Shell.lock(Path.join(tmp, "lock/conductor.lock"))
      {:os_pid, pid} = Port.info(holder, :os_pid)
      # flock and its child, which holds the pipe of the holder open.
      System.cmd("sh", ["-c", "kill -TERM $(cat /proc/#{pid}/task/*/children) #{pid}"])
      assert_receive {^holder, {:exit_status, _code}}, 5_000
    end
  end

  # Every OS call of Deploy goes through the Shell Adapter (guides/architecture/boundary.md, rule 4).
  test "no module of Deploy calls the operating system itself" do
    calls = ~r/System\.cmd|Port\.open|:os\.cmd|System\.shell/

    found =
      for file <- [
            "lib/conductor/runtime/deploy.ex" | Path.wildcard("lib/conductor/runtime/deploy/*.ex")
          ],
          Regex.match?(calls, File.read!(file)),
          do: file

    assert found == []
  end
end
