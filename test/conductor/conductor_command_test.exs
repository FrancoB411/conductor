defmodule Conductor.ConductorCommandTest do
  # dendral/conductor#686: `conductor start` and `conductor status` (scripts/conductor) end with the line that opens
  # the TechLead, and a start that fails ends with its error. The stand-in systemctl (test/fixtures/shell/systemd) runs
  # a unit of this test, whose start succeeds or fails; the stand-in sudo runs its command as the test's user, who is
  # the unit's user.
  # dendral/conductor#739: "The stop command leaves no copy running". `conductor stop` runs on stand-in copies
  # (test/support/copies.ex).
  use ExUnit.Case, async: true

  alias Conductor.Test.Copies

  @moduletag :tmp_dir
  @attach "Open the TechLead: conductor attach tech-lead"

  setup %{tmp_dir: tmp} do
    bin = Path.join(tmp, "bin")
    File.mkdir_p!(bin)
    File.ln_s!(Path.expand("test/fixtures/shell/sudo"), Path.join(bin, "sudo"))
    File.write!(Path.join(bin, "journalctl"), "#!/bin/sh\ncat '#{tmp}/journal' 2>/dev/null\n")
    File.chmod!(Path.join(bin, "journalctl"), 0o755)

    File.write!(Path.join(tmp, "tools.conf"), """
    TOOL=tmux:/nix/store/x-tmux/bin/tmux
    TOOL=node-exporter:/nix/store/x-ne/bin/node_exporter
    """)

    {user, 0} = System.cmd("id", ["-un"])

    env = %{
      "HOME" => tmp,
      "PATH" =>
        Enum.join([bin, Path.expand("test/fixtures/shell/systemd"), "/usr/bin", "/bin"], ":"),
      "FAKE_SYSTEMD_UNIT" => Path.join(tmp, "conductor.service"),
      "FAKE_SYSTEMD_STATE" => Path.join(tmp, "systemd.state"),
      "FAKE_SYSTEMD_LOG" => Path.join(tmp, "systemd.log"),
      "FAKE_SYSTEMD_JOURNAL" => Path.join(tmp, "journal"),
      "CONDUCTOR_TOOLS_CONF" => Path.join(tmp, "tools.conf")
    }

    {:ok, %{env: env, user: String.trim(user)}}
  end

  defp unit(ctx, exec),
    do:
      File.write!(ctx.env["FAKE_SYSTEMD_UNIT"], """
      User=#{ctx.user}
      ExecStartPre=true
      ExecStart=#{exec}
      ExecReload=#{exec}
      """)

  defp conductor(ctx, arg),
    do:
      System.cmd(Path.expand("scripts/conductor"), [arg],
        env: Enum.to_list(ctx.env),
        stderr_to_stdout: true
      )

  defp last_line(out), do: out |> String.split("\n", trim: true) |> List.last()

  test "a start that works ends with the line that opens the TechLead", ctx do
    unit(ctx, "echo 'start: Conductor works'")
    {out, 0} = conductor(ctx, "start")
    assert out =~ "start: Conductor works"
    assert last_line(out) == @attach
  end

  test "a start that fails ends with its error, not the line", ctx do
    unit(ctx, "false")
    {out, 1} = conductor(ctx, "start")
    assert last_line(out) == "conductor: the start failed: the lines above say why."
    refute out =~ @attach
  end

  test "the status ends with the line that opens the TechLead, after the pinned tools", ctx do
    unit(ctx, "true")
    File.write!(ctx.env["FAKE_SYSTEMD_STATE"], "active\n")
    {out, 0} = conductor(ctx, "status")
    assert out =~ "conductor: the pinned tmux: /nix/store/x-tmux/bin/tmux"
    assert out =~ "conductor: the pinned node-exporter: /nix/store/x-ne/bin/node_exporter"
    assert last_line(out) == @attach
  end

  test "the status names the state of the two units of the machine metrics (conductor#668)",
       ctx do
    unit(ctx, "true")
    File.write!(ctx.env["FAKE_SYSTEMD_STATE"], "active\n")
    File.write!(ctx.env["FAKE_SYSTEMD_STATE"] <> ".conductor-metrics", "active\n")
    {out, 0} = conductor(ctx, "status")
    assert out =~ "conductor: the unit conductor-metrics is active.\n"
    assert out =~ "conductor: the unit conductor-node-exporter is inactive.\n"
  end

  describe "conductor stop" do
    setup %{tmp_dir: tmp} do
      dir = Path.join(tmp, "copies")
      {:ok, %{copies: Copies.home(dir)}}
    end

    test "ends the copy that watches, waits until it is gone, then ends the holder", %{copies: c} do
      Copies.start(c, "green", "old-commit", "watch")
      Copies.start(c, "blue", "new-commit", "hold")

      assert {_out, 0} = Copies.stop(c)
      assert Copies.ended(c.home) == ["green", "blue"]
      assert Copies.running(c.home) == []
      refute File.exists?(Copies.failed(c.home))
    end

    test "exits with an error that names a watcher that does not end, and leaves the holder", %{
      copies: c
    } do
      Copies.start(c, "green", "old-commit", "deaf")
      Copies.start(c, "blue", "new-commit", "hold")

      {out, code} = Copies.stop(c, [{"CONDUCTOR_STOP_SECS", "1"}])
      assert code == 1
      assert out =~ "conductor: green still runs"
      refute out =~ "Conductor stopped"
      # The end of the holder would hand its Lock to the watcher.
      assert Copies.ended(c.home) == []
      refute File.exists?(Copies.failed(c.home))
    end

    test "ends a standby that a Deploy starts at that moment", %{copies: c} do
      Copies.start(c, "blue", "old-commit", "deploy")

      assert {_out, 0} = Copies.stop(c)
      # The Deploy started the standby after the stop began.
      assert length(Copies.started(c.home)) == 2
      assert Copies.running(c.home) == []
      assert Copies.lock_free?(c.home)
    end

    test "ends each copy also when the unit is not active, as after a stop that failed", %{
      copies: c
    } do
      Copies.start(c, "blue", "new-commit", "hold")
      File.write!(Map.new(c.env)["FAKE_SYSTEMD_STATE"], "failed\n")

      assert {_out, 0} = Copies.stop(c)
      assert Copies.running(c.home) == []
    end

    test "says that nothing runs when no copy runs", %{copies: c} do
      File.write!(Map.new(c.env)["FAKE_SYSTEMD_STATE"], "inactive\n")
      {out, 0} = Copies.stop(c)
      assert out =~ "conductor: no copy runs: nothing to stop."
    end
  end
end
