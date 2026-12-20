defmodule Conductor.Features.Conductor622Test do
  # dendral/conductor#622: the Owner starts and stops Conductor with the command `conductor`, and systemd runs the root
  # step of the Card users' setup at each start. Each scenario runs the real one-time setup
  # (scripts/setup-session-helper.sh on) in its test mode, under a temporary root. That setup fills the real unit file
  # (priv/systemd/conductor.service) and installs the real command (scripts/conductor). The stand-in systemctl
  # (test/fixtures/shell/systemd/systemctl) runs the lines of that unit as systemd runs them, with the unit's own
  # PATH. The stand-in sudo (test/fixtures/shell/sudo) runs its command as the test's user. So the unit runs the real
  # root step and the real scripts/start.sh, and no test changes the systemd, the sudo rules or the users of the
  # machine. The Mix task's logic runs after scripts/start.sh, as in test/support/start_command.ex.
  # The reboot of Workstation-1 is the smoke test: the Owner Step of the Card.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: true, file: "conductor-622.feature"

  alias Conductor.Start.Program
  alias Conductor.StartCommand

  @moduletag :tmp_dir

  # The Conductor user of each scenario. The stand-in sudo runs each command of this user as the test's user.
  @user "conductor"

  setup %{tmp_dir: tmp} do
    start = StartCommand.home(tmp)
    root = Path.join(tmp, "root")

    # The unit's PATH holds ~/.local/bin, the folder of the AI Coding Tool, and the Nix profile.
    profile = Path.join(start.home, ".nix-profile/bin")
    local = Path.join(start.home, ".local/bin")
    File.mkdir_p!(profile)
    File.mkdir_p!(local)
    File.ln_s!(Path.expand("test/fixtures/shell/nix/nix"), Path.join(profile, "nix"))
    File.write!(Path.join(local, "claude"), "#!/bin/sh\nexit 0\n")
    File.chmod!(Path.join(local, "claude"), 0o755)

    systemd = Path.join(tmp, "systemd")

    env =
      StartCommand.env(start, [
        {"PATH",
         Enum.join(
           [Path.expand("test/fixtures/shell/systemd"), Path.expand("test/fixtures/shell")] ++
             [System.get_env("PATH")],
           ":"
         )},
        # The devShell adds the stand-in mix only, so the claude of the unit's PATH is the one that runs.
        {"FAKE_NIX_SHELL_PATH", Path.expand("test/fixtures/shell/build")},
        {"SETUP_HELPER_TEST", "1"},
        {"SETUP_HELPER_ROOT", root},
        {"SETUP_HELPER_HOME", start.home},
        {"PODMAN", "/nix/store/0000-podman/bin/podman"},
        {"FAKE_SYSTEMD_UNIT", Path.join(root, "etc/systemd/system/conductor.service")},
        {"FAKE_SYSTEMD_STATE", systemd <> ".state"},
        {"FAKE_SYSTEMD_LOG", systemd <> ".log"}
      ])

    {:ok, %{start: start, root: root, env: env}}
  end

  # The one-time setup of the Owner: `sudo scripts/setup-session-helper.sh on <conductor user>`.
  defp setup_once(%{start: start, env: env}, settings \\ []) do
    StartCommand.env_file(
      start,
      ["GITEA_TOKEN=read-622", "CONDUCTOR_REPO=#{start.origin}"] ++ settings
    )

    assert {out, 0} =
             System.cmd(Path.expand("scripts/setup-session-helper.sh"), ["on", @user],
               env: env,
               stderr_to_stdout: true
             )

    out
  end

  defp systemctl(%{env: env}, args),
    do:
      System.cmd(Path.expand("test/fixtures/shell/systemd/systemctl"), args,
        env: env,
        stderr_to_stdout: true
      )

  defp conductor(%{root: root, env: env}, verb),
    do:
      System.cmd(Path.join(root, "usr/local/bin/conductor"), [verb],
        env: env,
        stderr_to_stdout: true
      )

  defp path(%{root: root}, file), do: Path.join(root, file)

  defp rule(ctx), do: path(ctx, "etc/sudoers.d/conductor-card-users")
  defp helper(ctx), do: path(ctx, "opt/dendral-session-helper/session-user-root.sh")
  defp lock(%{start: start}), do: Path.join(start.home, "conductor/lock/conductor.lock")

  defp sha256(file), do: :sha256 |> :crypto.hash(File.read!(file)) |> Base.encode16(case: :lower)

  # The rule lets the Conductor user run the installed helper as root, pinned by its sha256: the restart of an
  # Engineer runs that helper first (Conductor.Adapters.AISession.ClaudeCode.CardUser).
  defp assert_engineer_start_allowed(ctx) do
    rule = File.read!(rule(ctx))

    assert rule =~
             "\n#{@user} ALL=(root) NOPASSWD: sha256:#{sha256(helper(ctx))} #{helper(ctx)} *\n"

    assert rule =~ "\n#{@user} ALL=(%dendral-cards) NOPASSWD: ALL\n"
    assert File.read!(helper(ctx)) == File.read!("priv/adapters/shell/session-user-root.sh")

    visudo = System.find_executable("visudo") || existing("/usr/sbin/visudo")

    if visudo,
      do: assert({_out, 0} = System.cmd(visudo, ["-cf", rule(ctx)], stderr_to_stdout: true))
  end

  defp existing(file), do: if(File.exists?(file), do: file)

  # A process of `program` and `args` that the test owns: `{port, os pid}`.
  defp process(program, args) do
    port =
      Port.open({:spawn_executable, program}, [
        :binary,
        :exit_status,
        :stderr_to_stdout,
        args: args
      ])

    {:os_pid, pid} = Port.info(port, :os_pid)
    on_exit(fn -> System.cmd("bash", ["-c", "kill #{pid} 2>/dev/null || true"]) end)
    {port, pid}
  end

  # The release of the copy Blue at master: the stand-in release (test/fixtures/shell/release) in the folder of the
  # release, so its command line names that folder. It holds the Lock once it says "held".
  defp blue_release(%{start: start} = ctx) do
    bin = Path.join(start.home, "conductor/blue/_build/prod/rel/conductor/bin")
    File.mkdir_p!(bin)
    File.cp!("test/fixtures/shell/release", Path.join(bin, "conductor"))
    File.chmod!(Path.join(bin, "conductor"), 0o755)
    {port, pid} = process(Path.join(bin, "conductor"), [lock(ctx), "blue", start.master])
    assert_receive {^port, {:data, "held\n"}}, 5_000
    {port, pid}
  end

  defp lock_free?(ctx), do: match?({_, 0}, System.cmd("flock", ["-n", lock(ctx), "true"]))

  # Scenario: The workstation boots and every session comes back

  defgiven ~r/^Conductor ran the TechLead and one Engineer before a reboot\z/, _, ctx do
    setup_once(ctx)
    # The one-time setup enabled the unit, so systemd starts it at each boot.
    assert File.read!(ctx.env |> Map.new() |> Map.fetch!("FAKE_SYSTEMD_LOG")) =~
             "enable conductor\n"

    {:ok, %{}}
  end

  defwhen ~r/^systemd starts the service conductor at boot\z/, _, ctx do
    assert {out, 0} = systemctl(ctx, ["start", "conductor"])

    # The unit ran scripts/start.sh, which ran mix conductor.start in the devShell of Blue. Its logic runs here, with the
    # real check of the AI Coding Tool's program.
    started = StartCommand.start(ctx.start, program: &Program.check/1)
    {:ok, %{out: out, started: started}}
  end

  defthen ~r/^Conductor starts the TechLead\z/, _, %{start: start, out: out, started: started} do
    assert started.result == :ok, inspect({out, started.said})

    # The new session of Conductor gets the unit's PATH, which holds ~/.local/bin: so the TechLead's claude runs
    # (conductor#622, "Why It Matters": the user unit's PATH had no ~/.local/bin).
    env_file = File.read!(StartCommand.run_dir(start) <> ".env")
    [path] = Regex.run(~r/^export PATH='([^']*)'/m, env_file, capture: :all_but_first)
    claude = Path.join(start.home, ".local/bin/claude")
    assert :os.find_executable(~c"claude", to_charlist(path)) == to_charlist(claude)
    assert path =~ Path.join(start.home, ".local/bin")
  end

  defthen ~r/^the TechLead restarts the Engineer of the Card\z/, _, %{out: out} = ctx do
    # The root step ran before the start, as root, from the root copy: the Engineer's start has its rule and helper. The
    # one-time setup wrote each part, so at boot the step writes nothing.
    assert out =~ "root step: each part matches the root copy"
    assert_engineer_start_allowed(ctx)
  end

  # Scenario: The start installs a missing sudo rule

  defgiven ~r/^a script deleted the sudo rule of the Card users\z/, _, ctx do
    setup_once(ctx)
    assert {_out, 0} = systemctl(ctx, ["start", "conductor"])
    # Dendral-Platform's workspace-sudo.sh off deletes the rule and the helper.
    File.rm!(rule(ctx))
    File.rm!(helper(ctx))
    {:ok, %{}}
  end

  defwhen ~r/^the Owner runs conductor start\z/, _, ctx do
    {out, code} = conductor(ctx, "start")
    {:ok, %{out: out, code: code}}
  end

  defthen ~r/^the root step installs the sudo rule again\z/, _, %{out: out, code: code} = ctx do
    assert code == 0, out
    assert out =~ "root step: wrote #{rule(ctx)}"
    assert out =~ "root step: wrote #{helper(ctx)}"
    assert File.stat!(rule(ctx)).mode |> Bitwise.band(0o777) == 0o440
  end

  defthen ~r/^Conductor starts the Engineer of a Card in Build\z/, _, %{out: out} = ctx do
    assert_engineer_start_allowed(ctx)

    # The running unit reloaded: the root step, then the start again, which names the state of the Lock.
    assert out =~ "conductor: no copy holds the Lock"
    assert out =~ "conductor: the start page: http://127.0.0.1:4010"
    assert lines(ctx.start.mix_log) |> Enum.count(&(&1 =~ "conductor.start")) == 2
  end

  # Scenario: The start refuses with no program of the AI Coding Tool

  defgiven ~r/^the setting AI_TOOL_PROGRAM names a file that does not exist\z/,
           _,
           %{tmp_dir: tmp} = ctx do
    missing = Path.join(tmp, "no-such-tool/claude")
    setup_once(ctx, ["AI_TOOL_PROGRAM=#{missing}"])
    {:ok, %{missing: missing}}
  end

  defthen ~r/^the start stops and names the setting and the missing program\z/,
          _,
          %{out: out, code: code, missing: missing} = ctx do
    assert code == 0, out
    started = StartCommand.start(ctx.start, program: &Program.check/1)
    assert {:error, reason} = started.result
    assert reason =~ "AI_TOOL_PROGRAM names #{missing}"
    assert ("start: " <> reason) in started.said
    # The start stopped before the build: no release was built, and no session started.
    refute Enum.any?(lines(ctx.start.mix_log), &(&1 =~ "release"))
    refute File.exists?(ctx.start.tmux_log)
  end

  # Scenario: The Owner stops Conductor and the Engineers keep working

  defgiven ~r/^Conductor runs with two Engineers\z/, _, ctx do
    setup_once(ctx)
    assert {_out, 0} = systemctl(ctx, ["start", "conductor"])
    {release, _pid} = blue_release(ctx)
    sleep = System.find_executable("sleep")
    engineers = for _ <- 1..2, do: elem(process(sleep, ["60"]), 1)
    {:ok, %{release: release, engineers: engineers}}
  end

  defwhen ~r/^the Owner runs conductor stop\z/, _, ctx do
    {out, code} = conductor(ctx, "stop")
    {:ok, %{out: out, code: code}}
  end

  defthen ~r/^Conductor stops\z/, _, %{out: out, code: code, release: release} = ctx do
    assert code == 0, out
    assert out =~ "conductor: stopped blue at commit #{String.slice(ctx.start.master, 0, 7)}"
    assert_receive {^release, {:exit_status, _}}, 5_000
    assert lock_free?(ctx)
  end

  defthen ~r/^the sessions of the two Engineers keep running\z/,
          _,
          %{engineers: engineers} = ctx do
    for pid <- engineers, do: assert(File.exists?("/proc/#{pid}"))

    # systemd ends only the unit's main process at a stop, never the tmux servers that the start began.
    unit = File.read!(path(ctx, "etc/systemd/system/conductor.service"))
    assert StartCommand.unit_settings(unit)["KillMode"] == ["process"]
  end

  # Scenario: The Owner reads which copy works

  defgiven ~r/^Conductor runs on the copy Blue\z/, _, ctx do
    setup_once(ctx)
    assert {_out, 0} = systemctl(ctx, ["start", "conductor"])
    blue_release(ctx)
    {:ok, %{}}
  end

  defwhen ~r/^the Owner runs conductor status\z/, _, ctx do
    {out, code} = conductor(ctx, "status")
    {:ok, %{out: out, code: code}}
  end

  defthen ~r/^the command names the copy, its commit and the state of the service\z/,
          _,
          %{out: out, code: code} = ctx do
    assert code == 0, out
    assert out =~ "Active: active"

    assert out =~
             "conductor: blue works at commit #{String.slice(ctx.start.master, 0, 7)}, port 4011."
  end

  # Success Criteria: the boot start of the user unit is gone. The Card users' helper keeps its own `enable-linger`:
  # it turns on lingering for each Card's user, for rootless Podman, and starts no Conductor.
  test "no file of lib/ or priv/ names the boot start of the user unit" do
    helper = "priv/adapters/shell/session-user-root.sh"

    named =
      for file <- Path.wildcard("{lib,priv}/**/*"),
          File.regular?(file),
          text = File.read!(file),
          word <- ["Start.Boot", "boot-off", "enable-linger"],
          String.contains?(text, word),
          {file, word} != {helper, "enable-linger"},
          do: {file, word}

    assert named == []
  end

  defp lines(file) do
    case File.read(file) do
      {:ok, text} -> String.split(text, "\n", trim: true)
      {:error, :enoent} -> []
    end
  end
end
