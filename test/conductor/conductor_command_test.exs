defmodule Conductor.ConductorCommandTest do
  # dendral/conductor#686: `conductor start` and `conductor status` (scripts/conductor) end with the line that opens
  # the TechLead, and a start that fails ends with its error. dendral/conductor#738: the start ends with 0 only when a
  # copy works. Conductor.Test.ConductorCommand gives the stand-ins, and Conductor.Test.StartCopy the new copy.
  # dendral/conductor#739: "The stop command leaves no copy running". `conductor stop` runs on stand-in copies
  # (test/support/copies.ex).
  use ExUnit.Case, async: true

  alias Conductor.Core.Helpers.Redact
  alias Conductor.Test.ConductorCommand
  alias Conductor.Test.Copies
  alias Conductor.Test.StartCopy

  @moduletag :tmp_dir
  # Each spelling of a secret that both filters must hide, and what each filter shows (conductor#756). Each value holds
  # the word "hidden". A new spelling is a new line here.
  @spellings [
    # The login header as an entry, with its name in quotes.
    {~S([{"authorization", "token hidden-1"}, {"id", "7"}]),
     ~S([{"authorization", [REDACTED]}, {"id", "7"}])},
    {~S([{~c"authorization", ~c"hidden-1"}]), ~S([{~c"authorization", ~c[REDACTED]}])},
    {~S({"Authorization": "token hidden-1", "id": 7}),
     ~S({"Authorization": [REDACTED], "id": 7})},
    {~S({'Authorization': 'token hidden-1', 'id': 7}),
     ~S({'Authorization': [REDACTED], 'id': 7})},
    {~S(%{"authorization" => ["Bearer hidden-1"], "id" => 7}),
     ~S(%{"authorization" => [[REDACTED]], "id" => 7})},
    {~S(%{:authorization => "hidden-1", id: 7}), "%{:authorization => [REDACTED], id: 7}"},
    {~S("authorization": token hidden-1, "id": 7), ~S("authorization": [REDACTED], "id": 7)},
    {~S({"authorization": "token hidden-1 hidden-2), ~S({"authorization": [REDACTED])},
    {~S({"authorization", "token hidden-1 hidden-2), ~S({"authorization", [REDACTED])},
    {~s(%{"authorization" =>\n  "token hidden-1"}), ~s(%{"authorization" =>\n  [REDACTED]})},
    # A map or a list inside a string that Elixir inspected, once and twice.
    {~S(got: "%{\"token\" => \"hidden-1\", \"id\" => 7}"),
     ~S(got: "%{\"token\" => [REDACTED], \"id\" => 7}")},
    {~S(got: "%{\\\"token\\\" => \\\"hidden 1 hidden-1\\\", \\\"id\\\" => 7}"),
     ~S(got: "%{\\\"token\\\" => [REDACTED], \\\"id\\\" => 7}")},
    {~S(got: "[{\"authorization\", \"token hidden-1\"}, {\"id\", 7}]"),
     ~S(got: "[{\"authorization\", [REDACTED]}, {\"id\", 7}]")},
    # An escaped quote inside the value.
    {~S(password: "hidden\"hidden 1" ok), "password: [REDACTED] ok"},
    {~S(password: 'hidden\'hidden 1' ok), "password: [REDACTED] ok"},
    {~S('password': "hidden-1\\" ok), "'password': [REDACTED] ok"},
    {~S(password: "hidden\"hidden-1), "password: [REDACTED]"},
    {~S({"token": "Bearer hidden-1\"hidden-2", "id": 7}), ~S({"token": [REDACTED], "id": 7})},
    {~S({"authorization": "token hidden\"hidden-1", "id": 7}),
     ~S({"authorization": [REDACTED], "id": 7})},
    {~S(got: "%{\"token\" => \"hidden\\\"hidden 1\", \"id\" => 7}"),
     ~S(got: "%{\"token\" => [REDACTED], \"id\" => 7}")},
    {~S(%{"token" => ["hidden 1"], "id" => 7}), ~S(%{"token" => [[REDACTED]], "id" => 7})},
    # A sentence that names the header stays.
    {~S(Send "authorization", "accept" and "host".),
     ~S(Send "authorization", "accept" and "host".)},
    {"the authorization of the session ended", "the authorization of the session ended"}
  ]

  @attach "Open the TechLead: conductor attach tech-lead"

  setup %{tmp_dir: tmp}, do: {:ok, ConductorCommand.setup(tmp)}

  defp unit(ctx, exec), do: ConductorCommand.unit(ctx, exec)
  defp conductor(ctx, arg, env \\ []), do: ConductorCommand.run(ctx, arg, env)

  # Runs `conductor start`: `{output, exit code, seconds}`.
  defp timed_start(ctx, env \\ []) do
    {micros, {out, code}} = :timer.tc(fn -> conductor(ctx, "start", env) end)
    {out, code, micros / 1_000_000}
  end

  defp last_line(out), do: out |> String.split("\n", trim: true) |> List.last()

  test "a start that works ends with the line that opens the TechLead", ctx do
    unit(ctx, "echo 'start: Conductor works'; " <> StartCopy.works(ctx.home, ctx.sessions))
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

  test "a start waits for a copy that takes the Lock after 3 seconds, and ends with 0", ctx do
    unit(ctx, StartCopy.works(ctx.home, ctx.sessions, 3))
    {out, code, secs} = timed_start(ctx)
    assert code == 0, out
    assert out =~ "conductor: blue works at commit abc1234.\n"
    assert last_line(out) == @attach
    # At least the 3 s of the copy, and far from the 120 s of the wait, also on a busy machine.
    assert secs >= 3 and secs < 30
  end

  test "a start names the copy also when the copy holds the Lock before it writes its name",
       ctx do
    unit(ctx, StartCopy.works_unnamed(ctx.home, ctx.sessions))
    {out, code} = conductor(ctx, "start")
    assert code == 0, out
    assert out =~ "conductor: blue works at commit abc1234.\n"
    refute out =~ "works at commit ."
  end

  # CI run 25009: the copy tried once, while a look of the command held the Lock, and ended.
  test "a start names the copy also when a look at the Lock holds it as the copy first tries",
       ctx do
    unit(ctx, StartCopy.works_after_a_look(ctx.home, ctx.sessions))
    {out, code} = conductor(ctx, "start", [{"CONDUCTOR_START_WAIT", "30"}])
    assert code == 0, out
    assert out =~ "conductor: blue works at commit abc1234.\n"
  end

  test "a start whose copy ends fails before the 2 minutes end, and shows no secret", ctx do
    lines = [
      "** (RuntimeError) the copy of #{ctx.home}/conductor/blue crashed",
      "Authorization: Bearer hidden-1",
      "header Bearer hidden-3",
      "SECRET_KEY_BASE=hidden-4 PORT=4011",
      "GET /api?token=hidden-5&page=2",
      ~s({"api_key": "hidden-6"}),
      "git clone https://bot:hidden-7@gitea:3000/x.git",
      "Authorization: token hidden-2",
      ~s(%{"password" => "hidden-8"}),
      ~s(password: "hidden 9 hidden-9"),
      "password: 'hidden 10 hidden-10'"
    ]

    unit(ctx, StartCopy.crashes(ctx.home, ctx.sessions, lines))
    {out, code, secs} = timed_start(ctx)

    assert code == 1
    assert secs < 30
    assert out =~ "** (RuntimeError) the copy of ~/conductor/blue crashed\n"

    # The two filters give the same result (conductor#743): the command shows each line as Redact does.
    for line <- lines do
      shown = line |> String.replace(ctx.home, "~") |> Redact.redact()
      assert shown in String.split(out, "\n"), "the command does not show: #{shown}"
    end

    assert out =~ "PORT=4011\n"
    assert out =~ "&page=2\n"
    assert out =~ "@gitea:3000/x.git\n"
    refute out =~ "hidden"
    refute out =~ @attach

    assert last_line(out) ==
             "conductor: the start failed: the new copy ended before it held the Lock. Conductor does not work."
  end

  test "both filters hide each spelling of a secret, and give the same result", ctx do
    for {line, shown} <- @spellings do
      assert Redact.redact(line) == shown
      assert Redact.redact(shown) == shown
      assert Redact.scan(shown, []) == []
    end

    # The command shows the last 20 lines of the log, so each start gets a part of the table.
    for part <- Enum.chunk_every(@spellings, 12) do
      unit(ctx, StartCopy.crashes(ctx.home, ctx.sessions, Enum.map(part, &elem(&1, 0))))
      {out, 1} = conductor(ctx, "start")
      assert out =~ Enum.map_join(part, &(elem(&1, 1) <> "\n"))
      refute out =~ "hidden"
    end
  end

  test "a start whose copy never takes the Lock fails at the end of the wait", ctx do
    unit(ctx, StartCopy.hangs(ctx.home, ctx.sessions))
    {out, 1} = conductor(ctx, "start", [{"CONDUCTOR_START_WAIT", "1"}])

    assert last_line(out) ==
             "conductor: the start failed: the new copy holds no Lock after 1 s. Conductor does not work."
  end

  test "a start whose copy wrote no log prints no line of an old copy", ctx do
    log = Path.join(ctx.home, "conductor/server-blue.log")
    # The session of the copy is gone at once.
    unit(ctx, "true")
    File.mkdir_p!(Path.dirname(log))
    File.write!(log, "a line of the old copy\n")
    File.touch!(log, System.os_time(:second) - 60)
    {out, 1} = conductor(ctx, "start")
    assert out =~ "the new copy wrote no line into the server log, ~/conductor/server-blue.log."
    refute out =~ "a line of the old copy"
  end

  test "the status ends with the line that opens the TechLead, after the pinned tools", ctx do
    unit(ctx, "true")
    File.write!(ctx.env["FAKE_SYSTEMD_STATE"], "active\n")
    {out, 0} = conductor(ctx, "status")
    assert out =~ "conductor: the pinned tmux: #{Path.expand("test/fixtures/shell/tmux")}"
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
