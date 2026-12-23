defmodule Conductor.Features.Conductor686Test do
  # dendral/conductor#686: `conductor start` and `conductor status` end with the line that opens the TechLead, and
  # `conductor attach` in a session that Conductor started runs the command of scripts/conductor, not the release's own
  # `bin/conductor`. Each scenario runs the real one-time setup (scripts/setup-session-helper.sh on) in its test mode,
  # under a temporary root, then the installed command, as in test/features/conductor_676_test.exs. The start and the
  # status read a unit of this test, whose start succeeds at once: the stand-in systemctl
  # (test/fixtures/shell/systemd) runs it. Erlang's launcher puts `<root>/erts-<v>/bin:<root>/bin` of the release
  # before the PATH of the BEAM; scenario 3 builds that PATH with a stand-in of the release's `bin/conductor`, and
  # takes the PATH of the session from it as config/runtime.exs does (Conductor.Runtime.Deploy.ReleasePath).
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: true, file: "conductor-686.feature"

  alias Conductor.Runtime.Deploy.ReleasePath
  alias Conductor.Test.StartCopy

  @user "dendral-session"
  @usage "Usage: conductor COMMAND [ARGS]"

  # A folder of its own: the path goes into the unit, which takes no comma of a test name in a path.
  setup do
    tmp = Path.join(System.tmp_dir!(), "conductor-686-#{System.unique_integer([:positive])}")
    File.mkdir_p!(tmp)
    on_exit(fn -> File.rm_rf!(tmp) end)

    root = Path.join(tmp, "root")
    bin = Path.join(tmp, "bin")
    File.mkdir_p!(bin)
    File.ln_s!(Path.expand("test/fixtures/shell/sudo"), Path.join(bin, "sudo"))
    File.write!(Path.join(bin, "journalctl"), "#!/bin/sh\ncat '#{tmp}/journal' 2>/dev/null\n")
    File.chmod!(Path.join(bin, "journalctl"), 0o755)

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
      "HOME" => Path.join(tmp, "home/#{@user}"),
      "PATH" => path,
      "FAKE_NIX_STORE" => Path.join(tmp, "nix/store"),
      "FAKE_NIX_LOG" => Path.join(tmp, "nix.log"),
      "FAKE_SYSTEMD_UNIT" => Path.join(root, "etc/systemd/system/conductor.service"),
      "FAKE_SYSTEMD_STATE" => Path.join(tmp, "systemd.state"),
      "FAKE_SYSTEMD_LOG" => Path.join(tmp, "systemd.log"),
      "FAKE_SYSTEMD_JOURNAL" => Path.join(tmp, "journal"),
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

    # The unit of this test: the user of the installed unit, and a start whose copy takes the Lock at once.
    unit = Path.join(tmp, "conductor.service")
    copy = StartCopy.works(env["HOME"], env["FAKE_TMUX_SESSIONS"])
    File.write!(unit, "User=#{@user}\nExecStartPre=true\nExecStart=#{copy}\nExecReload=true\n")

    {:ok,
     %{
       tmp: tmp,
       env: Map.put(env, "FAKE_SYSTEMD_UNIT", unit),
       local: Path.join(root, "usr/local/bin")
     }}
  end

  defp conductor(ctx, arg),
    do:
      System.cmd(Path.join(ctx.local, "conductor"), [arg],
        env: Enum.to_list(ctx.env),
        stderr_to_stdout: true
      )

  defp last_line(out), do: out |> String.split("\n", trim: true) |> List.last()

  # Scenario: The user starts Conductor

  defgiven ~r/^Conductor is installed with the one-time setup\z/, _, ctx do
    assert File.exists?(Path.join(ctx.local, "conductor"))
    {:ok, %{}}
  end

  defwhen ~r/^the user runs conductor start\z/, _, ctx do
    {out, status} = conductor(ctx, "start")
    assert status == 0, out
    {:ok, %{out: out}}
  end

  defthen ~r/^its last line is "(?<line>[^"]+)"\z/, %{line: line}, ctx do
    assert last_line(ctx.out) == line
    {:ok, %{}}
  end

  # Scenario: The user reads the status

  defgiven ~r/^Conductor runs\z/, _, ctx do
    File.write!(ctx.env["FAKE_SYSTEMD_STATE"], "active\n")
    {:ok, %{}}
  end

  defwhen ~r/^the user runs conductor status\z/, _, ctx do
    {out, status} = conductor(ctx, "status")
    assert status == 0, out
    {:ok, %{out: out}}
  end

  # Scenario: A session that Conductor started

  defgiven ~r/^the TechLead's session, which Conductor started\z/, _, ctx do
    File.write!(ctx.env["FAKE_TMUX_SESSIONS"], "conductor\ntech-lead\n")

    # The release of a copy, with its own program `conductor`, and the PATH that Erlang's launcher gives its BEAM.
    release = Path.join(ctx.tmp, "conductor/blue/_build/prod/rel/conductor")
    File.mkdir_p!(Path.join(release, "bin"))
    File.mkdir_p!(Path.join(release, "erts-15.2/bin"))

    File.write!(Path.join(release, "bin/conductor"), """
    #!/bin/sh
    echo '#{@usage}'
    echo '  start_iex  remote'
    exit 1
    """)

    File.chmod!(Path.join(release, "bin/conductor"), 0o755)

    beam =
      Enum.join(
        [
          Path.join(release, "erts-15.2/bin"),
          Path.join(release, "bin"),
          ctx.local,
          ctx.env["PATH"]
        ],
        ":"
      )

    {:ok, %{session_path: ReleasePath.without_bin(beam, release)}}
  end

  defwhen ~r/^it runs conductor attach\z/, _, ctx do
    {out, status} =
      System.cmd("/bin/sh", ["-c", "conductor attach"],
        env: Enum.to_list(Map.put(ctx.env, "PATH", ctx.session_path)),
        stderr_to_stdout: true
      )

    {:ok, %{out: out, status: status}}
  end

  defthen ~r/^the command of scripts\/conductor answers with the list of sessions\z/, _, ctx do
    assert ctx.status == 0, ctx.out
    assert ctx.out =~ ~r/^tech-lead$/m
    assert File.read!(ctx.env["FAKE_TMUX_LOG"]) =~ "list-sessions"
    {:ok, %{}}
  end

  defthen ~r/^the usage of the Elixir release never shows\z/, _, ctx do
    refute ctx.out =~ @usage
    {:ok, %{}}
  end
end
