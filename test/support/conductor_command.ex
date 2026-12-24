defmodule Conductor.Test.ConductorCommand do
  @moduledoc """
  Runs the command `conductor` (scripts/conductor) in a temporary home, for test/conductor/conductor_command_test.exs
  and test/features/conductor_738_test.exs. The stand-in systemctl (test/fixtures/shell/systemd) runs a unit of the
  test, the stand-in sudo runs its command as the test's user, who is the unit's user, and the stand-in tmux
  (test/fixtures/shell/tmux) is the pinned tmux.
  """

  @doc "The context of a test in the folder `tmp`: the env of the command, its home, and the sessions of tmux."
  def setup(tmp) do
    bin = Path.join(tmp, "bin")
    File.mkdir_p!(bin)
    File.ln_s!(Path.expand("test/fixtures/shell/sudo"), Path.join(bin, "sudo"))
    File.write!(Path.join(bin, "journalctl"), "#!/bin/sh\ncat '#{tmp}/journal' 2>/dev/null\n")
    File.chmod!(Path.join(bin, "journalctl"), 0o755)

    File.write!(Path.join(tmp, "tools.conf"), """
    TOOL=tmux:#{Path.expand("test/fixtures/shell/tmux")}
    TOOL=node-exporter:/nix/store/x-ne/bin/node_exporter
    """)

    {user, 0} = System.cmd("id", ["-un"])
    sessions = Path.join(tmp, "tmux.sessions")

    env = %{
      "HOME" => tmp,
      "PATH" =>
        Enum.join([bin, Path.expand("test/fixtures/shell/systemd"), "/usr/bin", "/bin"], ":"),
      "FAKE_SYSTEMD_UNIT" => Path.join(tmp, "conductor.service"),
      "FAKE_SYSTEMD_STATE" => Path.join(tmp, "systemd.state"),
      "FAKE_SYSTEMD_LOG" => Path.join(tmp, "systemd.log"),
      "FAKE_SYSTEMD_JOURNAL" => Path.join(tmp, "journal"),
      "FAKE_TMUX_LOG" => Path.join(tmp, "tmux.log"),
      "FAKE_TMUX_SESSIONS" => sessions,
      "CONDUCTOR_TOOLS_CONF" => Path.join(tmp, "tools.conf")
    }

    %{env: env, home: tmp, sessions: sessions, user: String.trim(user)}
  end

  @doc "Writes the unit of the test: its start and its reload run `exec`."
  def unit(ctx, exec),
    do:
      File.write!(ctx.env["FAKE_SYSTEMD_UNIT"], """
      User=#{ctx.user}
      ExecStartPre=true
      ExecStart=#{exec}
      ExecReload=#{exec}
      """)

  @doc "Runs `conductor <arg>`, with `env` on top of the env of the test: `{output, exit code}`."
  def run(ctx, arg, env \\ []),
    do:
      System.cmd(Path.expand("scripts/conductor"), [arg],
        env: Enum.to_list(ctx.env) ++ env,
        stderr_to_stdout: true
      )
end
