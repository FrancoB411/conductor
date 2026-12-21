defmodule Conductor.Features.Conductor676Test do
  # dendral/conductor#676: `conductor attach` opens a session of the Conductor user with the tmux that the root step
  # pinned from Conductor's flake, not with the tmux of PATH, which may be another version that cannot reach the tmux
  # server of Conductor. Each scenario runs the real one-time setup (scripts/setup-session-helper.sh on) in its test
  # mode, under a temporary root, then the installed command. The stand-in nix (test/fixtures/shell/nix/nix) builds a
  # stand-in tmux that runs the stand-in tmux of test/fixtures/shell/tmux, which knows the sessions of the file
  # FAKE_TMUX_SESSIONS. The stand-in systemctl names the user of the unit, and the stand-in sudo runs its command as the
  # test's user. The tmux of PATH is a tmux of another version: each call fails, as 3.5a fails against a 3.7c server.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: true, file: "conductor-676.feature"

  @user "dendral-session"

  # A folder of its own: the path goes into the unit, which takes no comma of a test name in a path.
  setup do
    tmp = Path.join(System.tmp_dir!(), "conductor-676-#{System.unique_integer([:positive])}")
    File.mkdir_p!(tmp)
    on_exit(fn -> File.rm_rf!(tmp) end)

    root = Path.join(tmp, "root")

    # The Owner's PATH: a tmux of another version, and sudo.
    bin = Path.join(tmp, "bin")
    File.mkdir_p!(bin)
    File.ln_s!(Path.expand("test/fixtures/shell/sudo"), Path.join(bin, "sudo"))

    File.write!(Path.join(bin, "tmux"), """
    #!/bin/sh
    echo "$*" >> '#{tmp}/path-tmux.log'
    echo "server exited unexpectedly" >&2
    exit 1
    """)

    File.chmod!(Path.join(bin, "tmux"), 0o755)

    path =
      Enum.join(
        [
          bin,
          Path.expand("test/fixtures/shell/systemd"),
          Path.expand("test/fixtures/shell/nix"),
          "/usr/bin",
          "/bin"
        ],
        ":"
      )

    env = %{
      "SETUP_HELPER_TEST" => "1",
      "SETUP_HELPER_ROOT" => root,
      "SETUP_HELPER_HOME" => Path.join(tmp, "home/#{@user}"),
      "PATH" => path,
      "FAKE_NIX_STORE" => Path.join(tmp, "nix/store"),
      "FAKE_NIX_LOG" => Path.join(tmp, "nix.log"),
      "FAKE_SYSTEMD_UNIT" => Path.join(root, "etc/systemd/system/conductor.service"),
      "FAKE_SYSTEMD_STATE" => Path.join(tmp, "systemd.state"),
      "FAKE_SYSTEMD_LOG" => Path.join(tmp, "systemd.log"),
      "FAKE_SUDO_LOG" => Path.join(tmp, "sudo.log"),
      "FAKE_TMUX_LOG" => Path.join(tmp, "tmux.log"),
      "FAKE_TMUX_SESSIONS" => Path.join(tmp, "tmux.sessions"),
      "CONDUCTOR_TOOLS_CONF" => Path.join(root, "opt/dendral-session-helper/session-tools.conf")
    }

    {out, status} =
      System.cmd(Path.expand("scripts/setup-session-helper.sh"), ["on", @user],
        env: Enum.to_list(env),
        stderr_to_stdout: true
      )

    assert status == 0, out
    {:ok, %{tmp: tmp, env: env, command: Path.join(root, "usr/local/bin/conductor")}}
  end

  defp attach(ctx, args),
    do:
      System.cmd(ctx.command, ["attach" | args],
        env: Enum.to_list(ctx.env),
        stderr_to_stdout: true
      )

  defp sessions(ctx, names),
    do: File.write!(ctx.env["FAKE_TMUX_SESSIONS"], Enum.join(names, "\n") <> "\n")

  defp tmux_calls(ctx), do: File.read!(ctx.env["FAKE_TMUX_LOG"]) |> String.split("\n", trim: true)

  # Scenario: The Owner lists the sessions

  defgiven ~r/^Conductor runs and the TechLead session runs\z/, _, ctx do
    sessions(ctx, ["conductor", "tech-lead"])
    {:ok, %{}}
  end

  defgiven ~r/^the tmux on the Owner's PATH is another version than Conductor's\z/, _, ctx do
    assert {"server exited unexpectedly\n", 1} =
             System.cmd("/bin/sh", ["-c", "tmux ls"],
               env: Enum.to_list(ctx.env),
               stderr_to_stdout: true
             )

    {:ok, %{}}
  end

  defwhen ~r/^the Owner runs conductor attach as the Conductor user\z/, _, ctx do
    {out, status} = attach(ctx, [])
    {:ok, %{out: out, status: status}}
  end

  defthen ~r/^it lists the sessions, tech-lead among them\z/, _, ctx do
    assert ctx.status == 0, ctx.out
    assert ctx.out =~ ~r/^tech-lead$/m
    assert tmux_calls(ctx) == ["list-sessions"]
    # The pinned tmux ran as the Conductor user, and the tmux of PATH ran once: in the Given only.
    assert File.read!(ctx.env["FAKE_SUDO_LOG"]) =~ "-u #{@user} -- "
    assert File.read!(Path.join(ctx.tmp, "path-tmux.log")) == "ls\n"
    {:ok, %{}}
  end

  # Scenario: The Owner opens the TechLead

  defgiven ~r/^the TechLead session runs\z/, _, ctx do
    sessions(ctx, ["tech-lead"])
    {:ok, %{}}
  end

  defwhen ~r/^the Owner runs conductor attach tech-lead as the Conductor user\z/, _, ctx do
    {out, status} = attach(ctx, ["tech-lead"])
    {:ok, %{out: out, status: status}}
  end

  defthen ~r/^the TechLead session opens\z/, _, ctx do
    assert ctx.status == 0, ctx.out
    assert List.last(tmux_calls(ctx)) == "attach -t tech-lead"
    {:ok, %{}}
  end

  # Scenario: No session of that name

  defgiven ~r/^no session named nope runs\z/, _, ctx do
    sessions(ctx, ["conductor", "tech-lead"])
    {:ok, %{}}
  end

  defwhen ~r/^the Owner runs conductor attach nope\z/, _, ctx do
    {out, status} = attach(ctx, ["nope"])
    {:ok, %{out: out, status: status}}
  end

  defthen ~r/^it fails with an error that names the sessions that run\z/, _, ctx do
    assert ctx.status == 1

    assert ctx.out =~
             "conductor: no session nope runs. The sessions that run: conductor tech-lead."

    refute Enum.any?(tmux_calls(ctx), &String.starts_with?(&1, "attach"))
    {:ok, %{}}
  end
end
