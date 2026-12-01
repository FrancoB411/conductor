defmodule Conductor.Features.Conductor43Test do
  # dendral/conductor#43: make start runs its logic in the Mix task conductor.start, and start.sh only enters the run
  # copy's devShell. A step of the bootstrap runs the real `make start` in a temporary home, with the stand-in nix, mix
  # and tmux (test/support/start_command.ex). A step of the Mix task runs Conductor.Start.run/1 with the env vars that
  # start.sh gave the stand-in mix, as the scenarios of harness#322 run Starter.run/1. The real start on the
  # workstation is the smoke test of the Card.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  use Cabbage.Feature, async: true, file: "conductor-43.feature"

  alias Conductor.StartCommand

  @moduletag :tmp_dir

  @develop "--extra-experimental-features nix-command flakes develop"

  setup %{tmp_dir: tmp} do
    ctx = StartCommand.home(tmp)
    StartCommand.session_file(ctx, ["GITEA_TOKEN=read-43", "GITEA_REVIEWER_TOKEN=merge-43"])
    {:ok, Map.put(ctx, :env, [])}
  end

  # Scenario: make start runs the Mix task of the run copy

  defgiven ~r/^the run copy at origin\/master holds the Mix task conductor.start\z/, _, ctx do
    master =
      push(
        ctx,
        "lib/mix/tasks/conductor.start.ex",
        File.read!("lib/mix/tasks/conductor.start.ex")
      )

    env = [
      {"PATH", StartCommand.stand_in_nix() <> ":" <> StartCommand.machine_path(ctx)},
      {"FAKE_NIX_SHELL_PATH", Enum.join(StartCommand.stand_ins(), ":")}
    ]

    {:ok, %{env: env, master: master}}
  end

  defwhen ~r/^the TechLead runs make start\z/, _, ctx do
    {out, code} = StartCommand.run(ctx, ctx.env)
    {:ok, %{out: out, code: code}}
  end

  defthen ~r/^start.sh runs mix conductor.start in the devShell of the run copy\z/,
          _,
          %{code: code, out: out} = ctx do
    assert code == 0, out
    run = StartCommand.run_dir(ctx)
    assert File.regular?(Path.join(run, "lib/mix/tasks/conductor.start.ex"))

    # The stand-in mix is on PATH inside the devShell only.
    assert StartCommand.lines(ctx.mix_log) == ["#{run} deps.get", "#{run} conductor.start"]

    assert "#{@develop} #{run} --command bash -c mix deps.get && mix conductor.start" in StartCommand.lines(
             ctx.nix_log
           )

    # start.sh calls no tmux and no migration: the Mix task does. Comments and messages may name them.
    assert StartCommand.lines(ctx.tmux_log) == []

    code_lines =
      "scripts/start.sh"
      |> File.read!()
      |> String.split("\n")
      |> Enum.reject(&(&1 =~ ~r/^\s*(#|echo )/))

    refute Enum.any?(code_lines, &(&1 =~ ~r/\btmux\b|ecto\.migrate/))
  end

  defthen ~r/^the Mix task starts Conductor in the tmux session conductor\z/, _, ctx do
    %{result: :ok, said: said} = StartCommand.start(ctx)
    run = StartCommand.run_dir(ctx)

    assert StartCommand.lines(ctx.mix_log) == [
             "#{run} deps.get",
             "#{run} conductor.start",
             "#{run} ecto.migrate"
           ]

    assert StartCommand.lines(ctx.sessions) == ["conductor"]
    assert [new] = Enum.filter(StartCommand.lines(ctx.tmux_log), &(&1 =~ "new-session"))
    assert new =~ "new-session -d -s conductor -c #{run} "
    assert String.ends_with?(new, "nix #{@develop} #{run} --command iex -S mix phx.server")

    short = String.slice(ctx.master, 0, 7)
    assert Enum.any?(said, &(&1 =~ "at #{short} of master" and &1 =~ "port 4010"))
  end

  # Scenario: A build that fails leaves the old Conductor running

  defgiven ~r/^a running Conductor\z/, _, ctx do
    File.write!(ctx.sessions, "conductor\n")
    :ok
  end

  defgiven ~r/^a commit on origin\/master that does not compile\z/, _, ctx do
    push(ctx, "lib/conductor.ex", "defmodule Conductor do broken() end\n")
    {:ok, %{env: [{"FAKE_MIX_FAIL", "1"} | ctx.env]}}
  end

  defthen ~r/^make start exits with an error\z/, _, %{code: code, out: out} do
    assert code != 0
    assert out =~ "CompileError"
  end

  defthen ~r/^the old Conductor keeps running in the tmux session conductor\z/, _, ctx do
    assert StartCommand.lines(ctx.sessions) == ["conductor"]
    assert StartCommand.lines(ctx.tmux_log) == []
    refute File.exists?(ctx.mix_env)
  end

  # Scenario: An old Conductor that does not stop blocks the new one

  defgiven ~r/^a running Conductor whose process does not exit after its session stops\z/,
           _,
           ctx do
    File.write!(ctx.sessions, "conductor\n")

    # The old Conductor stands in as one OS process that outlives its session. The CI image has no kill program, so
    # the test uses the kill of sh.
    old = Port.open({:spawn_executable, System.find_executable("sleep")}, args: ["600"])
    {:os_pid, pid} = Port.info(old, :os_pid)
    on_exit(fn -> System.cmd("sh", ["-c", "kill #{pid}"]) end)
    File.write!(ctx.panes, "#{pid}\n")
    {:ok, %{old: pid}}
  end

  defwhen ~r/^the Mix task conductor.start runs\z/, _, ctx do
    {out, 0} = StartCommand.run(ctx)
    {:ok, %{out: out, started: StartCommand.start(ctx, wait_ms: 1_000)}}
  end

  defthen ~r/^no new tmux session conductor starts\z/, _, ctx do
    log = StartCommand.lines(ctx.tmux_log)
    assert "kill-session -t =conductor" in log
    refute Enum.any?(log, &(&1 =~ "new-session"))
    assert StartCommand.lines(ctx.sessions) == []

    # The env file holds the tokens: the failed start deletes it.
    refute File.exists?(StartCommand.run_dir(ctx) <> ".env")
  end

  defthen ~r/^the Mix task exits with an error that names the process of the old Conductor\z/,
          _,
          %{started: started, old: old} do
    assert {:error, reason} = started.result
    assert reason =~ "process #{old}"
    assert "start: #{reason}" in started.said
  end

  # Scenario: The Mix task starts no Poller of its own

  defgiven ~r/^a running Conductor with its Poller on\z/, _, ctx do
    File.write!(ctx.sessions, "conductor\n")
    :ok
  end

  defthen ~r/^the Mix task starts no Conductor application in its own process\z/, _, ctx do
    # The task loads the config only, and its own env vars never turn the Poller on: only the env file does.
    assert Mix.Task.requirements(Mix.Tasks.Conductor.Start) == ["app.config"]
    assert [_ | _] = env = ctx.mix_env |> File.read!() |> String.split(<<0>>, trim: true)
    refute Enum.any?(env, &String.starts_with?(&1, "BOARD_POLLER_ENABLED="))
  end

  defthen ~r/^only the new tmux session conductor runs a Poller after the start\z/,
          _,
          %{started: started} = ctx do
    assert started.result == :ok
    log = StartCommand.lines(ctx.tmux_log)
    assert [_new] = Enum.filter(log, &(&1 =~ "new-session"))

    assert Enum.find_index(log, &(&1 =~ "kill-session")) <
             Enum.find_index(log, &(&1 =~ "new-session"))

    assert StartCommand.lines(ctx.sessions) == ["conductor"]
    assert StartCommand.conductor_env(ctx)["BOARD_POLLER_ENABLED"] == "true"
  end

  # Scenario: No token is an argument of a command

  defgiven ~r/^the session file holds the read and merge tokens\z/, _, ctx do
    StartCommand.session_file(ctx, [
      "harness_gitea_tech_lead_token=read-43-secret",
      "harness_gitea_reviewer_token=merge-43-secret"
    ])

    :ok
  end

  defwhen ~r/^the Mix task conductor.start starts Conductor\z/, _, ctx do
    {:ok, StartCommand.make_start(ctx)}
  end

  defthen ~r/^no command that the Mix task runs has a token in its arguments\z/,
          _,
          %{started: started, out: out} = ctx do
    assert started.result == :ok
    assert [_ | _] = started.calls

    texts =
      [out | started.said] ++
        Enum.map(started.calls, &Enum.join(&1, " ")) ++ StartCommand.lines(ctx.tmux_log)

    refute Enum.any?(texts, &(&1 =~ ~r/read-43-secret|merge-43-secret/))
  end

  defthen ~r/^only the user can read the env file of the new session\z/, _, ctx do
    env_file = StartCommand.run_dir(ctx) <> ".env"
    assert {:ok, %File.Stat{mode: mode}} = File.stat(env_file)
    assert Bitwise.band(mode, 0o777) == 0o600

    env = StartCommand.conductor_env(ctx)
    assert env["harness_gitea_tech_lead_token"] == "read-43-secret"
    assert env["harness_gitea_reviewer_token"] == "merge-43-secret"
  end

  defp push(ctx, file, text) do
    path = Path.join(ctx.work, file)
    File.mkdir_p!(Path.dirname(path))
    File.write!(path, text)
    git!(["-C", ctx.work, "add", "--all"])
    git!(["-C", ctx.work | ~w(-c user.name=t -c user.email=t@t commit --quiet -m) ++ [file]])
    git!(["-C", ctx.work, "push", "--quiet", "origin", "master"])
    String.trim(git!(["-C", ctx.work, "rev-parse", "HEAD"]))
  end

  defp git!(args) do
    {out, 0} = System.cmd("git", args, stderr_to_stdout: true)
    out
  end
end
