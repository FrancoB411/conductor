defmodule Conductor.Features.Conductor705Test do
  # dendral/conductor#705: the kernel ends a process of one Engineer when the memory is full, and Conductor goes on.
  # The scenario runs the real one-time setup (scripts/setup-session-helper.sh on) in its test mode, under a temporary
  # root, and reads OOMPolicy from the unit that it installs. The test fills no memory: it ends the process with KILL,
  # as the kernel does, then does what systemd does for that OOMPolicy (man systemd.service, systemd 255). The stand-in
  # systemctl (test/fixtures/shell/systemd) runs the real ExecStop of the unit, so without the setting the stand-in
  # release (test/fixtures/shell/release) ends.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: true, file: "conductor-705.feature"

  alias Conductor.StartCommand

  # A folder of its own: the path goes into the unit, which takes no comma of a test name in a path.
  setup do
    tmp = Path.join(System.tmp_dir!(), "conductor-705-#{System.unique_integer([:positive])}")
    home = Path.join(tmp, "home")
    root = Path.join(tmp, "root")
    File.mkdir_p!(home)
    on_exit(fn -> File.rm_rf!(tmp) end)

    stand_ins = Enum.map(["", "systemd", "nix"], &Path.expand("test/fixtures/shell/#{&1}"))

    env = [
      {"PATH", Enum.join(stand_ins ++ [System.get_env("PATH")], ":")},
      {"HOME", home},
      {"SETUP_HELPER_TEST", "1"},
      {"SETUP_HELPER_ROOT", root},
      {"SETUP_HELPER_HOME", home},
      {"FAKE_NIX_STORE", Path.join(tmp, "nix/store")},
      {"FAKE_NIX_LOG", Path.join(tmp, "nix.log")},
      {"FAKE_SYSTEMD_UNIT", Path.join(root, "etc/systemd/system/conductor.service")},
      {"FAKE_SYSTEMD_STATE", Path.join(tmp, "systemd.state")},
      {"FAKE_SYSTEMD_LOG", Path.join(tmp, "systemd.log")},
      {"FAKE_SYSTEMD_JOURNAL", Path.join(tmp, "systemd.journal")}
    ]

    {out, status} = run(env, "scripts/setup-session-helper.sh", ["on", "conductor"])
    assert status == 0, out
    {:ok, %{home: home, env: Map.new(env)}}
  end

  defp run(env, program, args),
    do: System.cmd(Path.expand(program), args, env: Enum.to_list(env), stderr_to_stdout: true)

  defp systemctl(env, args), do: run(env, "test/fixtures/shell/systemd/systemctl", args)

  # A process that the test owns: `{port, os pid}`.
  defp process(program, args) do
    port = Port.open({:spawn_executable, program}, [:binary, :exit_status, args: args])
    {:os_pid, pid} = Port.info(port, :os_pid)
    on_exit(fn -> kill(pid) end)
    {port, pid}
  end

  defp kill(pid), do: System.cmd("bash", ["-c", "kill -KILL #{pid}"], stderr_to_stdout: true)

  defgiven ~r/^the unit conductor runs, with the session of an Engineer in its group\z/, _, ctx do
    File.write!(ctx.env["FAKE_SYSTEMD_STATE"], "active\n")

    # The release of the copy Blue, in the folder that the ExecStop of the unit looks for. It holds the Lock.
    bin = Path.join(ctx.home, "conductor/blue/_build/prod/rel/conductor/bin/conductor")
    lock = Path.join(ctx.home, "conductor/lock/conductor.lock")
    Enum.each([bin, lock], &File.mkdir_p!(Path.dirname(&1)))
    File.cp!("test/fixtures/shell/release", bin)
    File.chmod!(bin, 0o755)
    {release, _pid} = process(bin, [lock, "blue", "0123456789"])
    assert_receive {^release, {:data, "held\n"}}, 5_000

    {:ok, %{release: release, engineer: process(System.find_executable("sleep"), ["60"])}}
  end

  defwhen ~r/^the kernel ends a process of that session because the memory is full\z/, _, ctx do
    {session, pid} = ctx.engineer
    kill(pid)
    assert_receive {^session, {:exit_status, 137}}, 5_000

    # systemd reads the policy of the unit when the kernel ends a process of its group. `continue` changes nothing. Any
    # other policy, and no policy (the default is `stop`), ends the unit.
    unit = File.read!(ctx.env["FAKE_SYSTEMD_UNIT"])
    policy = StartCommand.unit_settings(unit)["OOMPolicy"]
    if policy != ["continue"], do: systemctl(ctx.env, ["stop", "conductor"])
    :ok
  end

  defthen ~r/^the unit conductor stays active\z/, _, ctx do
    assert systemctl(ctx.env, ["is-active", "conductor"]) == {"active\n", 0}
  end

  defthen ~r/^the release of Conductor keeps its process\z/, _, %{release: release} do
    refute_received {^release, {:exit_status, _}}
    assert Port.info(release, :os_pid)
  end
end
