defmodule Conductor.Test.Copies do
  @moduledoc """
  The two copies of Conductor for the tests of `conductor stop` (conductor#739): the stand-in release
  (test/fixtures/shell/release) runs in the release folder of each copy, and the stand-in systemctl
  (test/fixtures/shell/systemd) runs `stop-copy` of the real command as the ExecStop of the unit.
  """

  # Its own top-level boundary: only the tests of conductor#739 call it.
  use Conductor.Boundaries.Declare,
    top_level?: true,
    deps: [{Conductor, :compile}, Conductor.Adapters],
    exports: []

  import ExUnit.Assertions, only: [assert_receive: 2]
  import ExUnit.Callbacks, only: [on_exit: 1]

  alias Conductor.Adapters.Shell

  @command "scripts/conductor"

  @doc "A Conductor home in `tmp`, with the stand-in release in each copy, and an active unit: the home and the env."
  def home(tmp) do
    home = Path.join(tmp, "conductor")
    File.mkdir_p!(Path.join(home, "lock"))
    for copy <- ~w(blue green), do: install(release(home, copy))

    # A test that fails leaves no stand-in behind, also not a standby that no port of the test owns.
    on_exit(fn -> Enum.each(started(home), &kill/1) end)
    %{home: home, env: env(tmp)}
  end

  defp install(release) do
    File.mkdir_p!(Path.dirname(release))
    File.cp!("test/fixtures/shell/release", release)
    File.chmod!(release, 0o755)

    # The release holds the script that starts a standby, so the stop finds that script by the release folder too.
    start_copy = Path.expand("../lib/start-copy.sh", Path.dirname(release))
    File.mkdir_p!(Path.dirname(start_copy))
    File.cp!("priv/adapters/shell/start-copy.sh", start_copy)
  end

  # The env of the command: the stand-ins of sudo and systemctl come first on its PATH.
  defp env(tmp) do
    bin = Path.join(tmp, "bin")
    File.mkdir_p!(bin)
    File.ln_s!(Path.expand("test/fixtures/shell/sudo"), Path.join(bin, "sudo"))
    path = [bin, Path.expand("test/fixtures/shell/systemd"), System.get_env("PATH")]

    [
      {"HOME", tmp},
      {"PATH", Enum.join(path, ":")},
      {"FAKE_SYSTEMD_UNIT", unit(tmp)},
      {"FAKE_SYSTEMD_STATE", Path.join(tmp, "systemd.state")},
      {"FAKE_SYSTEMD_LOG", Path.join(tmp, "systemd.log")},
      {"FAKE_SYSTEMD_JOURNAL", Path.join(tmp, "journal")}
    ]
  end

  # The active unit, whose ExecStop is the real one.
  defp unit(tmp) do
    {user, 0} = System.cmd("id", ["-un"])
    unit = Path.join(tmp, "conductor.service")
    File.write!(unit, "User=#{user}ExecStop=#{Path.expand(@command)} stop-copy\n")
    File.write!(Path.join(tmp, "systemd.state"), "active\n")
    unit
  end

  @doc "Starts the copy `copy` at `commit` in the role `role` of the stand-in release, and waits until it is in it."
  def start(%{home: home}, copy, commit, role) do
    said = if role in ~w(watch deaf), do: "watches\n", else: "held\n"
    port = open(release(home, copy), [lock(home), copy, commit, role], File.cwd!())
    assert_receive {^port, {:data, ^said}}, 5_000
    port
  end

  @doc "Starts a process of the test in the folder `dir`: its OS process id."
  def process(program, args, dir) do
    {:os_pid, pid} = Port.info(open(program, args, dir), :os_pid)
    on_exit(fn -> kill(pid) end)
    pid
  end

  defp open(program, args, dir),
    do:
      Port.open({:spawn_executable, program}, [
        :binary,
        :exit_status,
        :stderr_to_stdout,
        args: args,
        cd: dir
      ])

  @doc "Runs `conductor stop`: its output and its exit code. `env` comes on top of the env of the home."
  def stop(copies, env \\ []),
    do:
      System.cmd(Path.expand(@command), ["stop"], env: copies.env ++ env, stderr_to_stdout: true)

  @doc "The copies that ended, in the order of their ends."
  def ended(home), do: for([copy, "ended"] <- log(home), do: copy)

  @doc """
  The process ids of the copies that started and still run. A zombie is an ended process: the container of CI has no
  init that reads the exit of a standby whose parent ended.
  """
  def running(home), do: Enum.filter(started(home), &Shell.alive?(String.to_integer(&1)))

  @doc "The process ids of the copies that started."
  def started(home), do: for([_copy, "started", pid] <- log(home), do: pid)

  @doc "True when no process holds the Lock."
  def lock_free?(home), do: match?({_, 0}, System.cmd("flock", ["-n", lock(home), "true"]))

  @doc "The file deploy-failed."
  def failed(home), do: Path.join(home, "deploy-failed")

  defp log(home) do
    case File.read(Path.join(home, "copies.log")) do
      {:ok, text} -> text |> String.split("\n", trim: true) |> Enum.map(&String.split/1)
      {:error, :enoent} -> []
    end
  end

  defp lock(home), do: Path.join(home, "lock/conductor.lock")
  defp release(home, copy), do: Path.join(home, "#{copy}/_build/prod/rel/conductor/bin/conductor")
  defp kill(pid), do: System.cmd("bash", ["-c", "kill -KILL #{pid}"], stderr_to_stdout: true)
end
