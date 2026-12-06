defmodule Conductor.Features.Conductor31Test do
  # dendral/conductor#31: Conductor starts or restarts with one command, and each Engineer and the harness keep running.
  # Each step runs the real `make start` in a temporary home (test/support/start_command.ex), with the stand-in tmux and
  # mix on its PATH, then the logic of the Mix task conductor.start (Conductor.Start.run/1) with the env vars that
  # make start gave it (conductor#43). So no real Conductor starts and no real session stops. The real start on the
  # workstation is the smoke test of the Card.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: scenario 3 and 4 load config/runtime.exs with process-wide env vars, and scenario 4 changes the config
  # of the AI Session Adapter.
  use Cabbage.Feature, async: false, file: "conductor-31.feature"

  alias Conductor.Adapters.AISession.ClaudeCode
  alias Conductor.StartCommand

  @moduletag :tmp_dir

  setup %{tmp_dir: tmp} do
    ctx = StartCommand.home(tmp)

    StartCommand.env_file(ctx, ["GITEA_TOKEN=read-31", "GITEA_REVIEWER_TOKEN=merge-31"])
    {:ok, ctx}
  end

  # Scenario: The Owner starts Conductor when none runs

  defgiven ~r/^no tmux session named conductor\z/, _, ctx do
    refute "conductor" in StartCommand.lines(ctx.sessions)
    :ok
  end

  defwhen ~r/^the Owner runs the start command\z/, _, ctx do
    {:ok, StartCommand.make_start(ctx)}
  end

  defthen ~r/^the tmux session conductor runs Conductor at the newest commit of master, with its Poller on\z/,
          _,
          ctx do
    run = StartCommand.assert_built(ctx)

    assert {head, 0} = System.cmd("git", ["-C", run, "rev-parse", "HEAD"])
    assert String.trim(head) == ctx.master

    assert [new] = Enum.filter(StartCommand.lines(ctx.tmux_log), &(&1 =~ "new-session"))
    assert new =~ "new-session -d -s conductor -c #{run} "
    assert new =~ StartCommand.server()
    assert StartCommand.lines(ctx.sessions) == ["conductor"]

    env = StartCommand.conductor_env(ctx)
    assert env["BOARD_POLLER_ENABLED"] == "true"
    assert env["PORT"] == "4011"
  end

  # Scenario: The Owner restarts Conductor while Engineers work

  defgiven ~r/^Conductor runs, and two Engineers run in their tmux sessions\z/, _, ctx do
    File.write!(ctx.sessions, "card-conductor-1\nconductor\ncard-harness-2\n")

    # The harness stands in as one OS process of the same user. The CI image has no kill program, so the tests use
    # the kill of sh.
    harness = Port.open({:spawn_executable, System.find_executable("sleep")}, args: ["600"])
    {:os_pid, pid} = Port.info(harness, :os_pid)
    on_exit(fn -> System.cmd("sh", ["-c", "kill #{pid}"]) end)
    {:ok, %{harness: pid}}
  end

  defthen ~r/^a new Conductor runs, and both Engineer sessions and the harness still run\z/,
          _,
          %{code: code, out: out, started: started, harness: harness} = ctx do
    assert code == 0, out
    assert started.result == :ok
    log = StartCommand.lines(ctx.tmux_log)

    # The command stops the session conductor only, and never the tmux server.
    assert Enum.filter(log, &(&1 =~ "kill")) == ["kill-session -t =conductor"]

    assert Enum.find_index(log, &(&1 =~ "kill-session")) <
             Enum.find_index(log, &(&1 =~ "new-session"))

    assert Enum.sort(StartCommand.lines(ctx.sessions)) ==
             ["card-conductor-1", "card-harness-2", "conductor"]

    assert {_out, 0} = System.cmd("sh", ["-c", "kill -0 #{harness}"])
  end

  # Scenario: Conductor reads its tokens from its own .env (conductor#115 replaced the harness's session file)

  defgiven ~r/^Conductor's .env holds the read and merge tokens, and no GITEA_ variable is set\z/,
           _,
           ctx do
    StartCommand.env_file(ctx, ["GITEA_TOKEN=read-31", "GITEA_REVIEWER_TOKEN=merge-31"])
    :ok
  end

  defthen ~r/^Conductor reads the Board with the read token and merges with the merge token\z/,
          _,
          %{code: code, out: out} = ctx do
    assert code == 0, out
    env = StartCommand.conductor_env(ctx)

    gitea = StartCommand.config(env)[Conductor.Adapters.GitHost.Gitea]
    assert gitea[:read_token] == "read-31"
    assert gitea[:merge_token] == "merge-31"
  end

  # Scenario: Conductor starts Engineers in the folder from its environment

  defgiven ~r/^the start command sets the Engineer folder to a folder the user owns\z/, _, ctx do
    %{code: 0, out: out} = StartCommand.make_start(ctx)
    folder = StartCommand.conductor_env(ctx)["ENGINEER_FOLDER"]
    assert folder == Path.join(ctx.home, "conductor-engineers"), out
    assert {:ok, %File.Stat{type: :directory, access: :read_write}} = File.stat(folder)
    {:ok, %{folder: folder}}
  end

  defwhen ~r/^the Owner drags a Card into Build\z/, _, ctx do
    # The drag makes Conductor run the AI Session Adapter's start for the Card (conductor#20), with the config that
    # config/runtime.exs reads from the start command's env vars. The repo of the Card is the local remote.
    config = Application.fetch_env!(:conductor, ClaudeCode)
    path = System.get_env("PATH")
    on_exit(fn -> Application.put_env(:conductor, ClaudeCode, config) end)
    on_exit(fn -> System.put_env("PATH", path) end)

    envs =
      ~w(FAKE_TMUX_LOG FAKE_TMUX_SESSIONS FAKE_SUDO_LOG SESSION_USER_TEST SESSION_USER_HOMEBASE)

    on_exit(fn -> Enum.each(envs, &System.delete_env/1) end)

    started = StartCommand.config(StartCommand.conductor_env(ctx))[ClaudeCode]
    homes = Path.join(ctx.home, "homes")
    File.mkdir_p!(homes)
    stand_ins = Path.expand("test/fixtures/shell") <> ":" <> path

    # The settings file of Claude Code is the file in the scenario's temporary home, never the real ~/.claude.json,
    # and the Card's Linux user is a home in it, which the stand-in sudo and the root helper's test mode make
    # (conductor#107). The root helper is Conductor's own copy, as the installed one exists on the workstation alone.
    Application.put_env(
      :conductor,
      ClaudeCode,
      started
      |> Keyword.put(:repo_base, Path.dirname(ctx.origin))
      |> Keyword.put(:claude_settings, Path.join(ctx.home, ".claude.json"))
      |> Keyword.put(:claude_login, Path.join(ctx.home, "no-login.json"))
      |> Keyword.put(:home_files, [])
      |> Keyword.put(:homes, homes)
      |> Keyword.put(:user_helper, config[:user_helper])
      |> Keyword.put(:user_env, [{"PATH", stand_ins}])
    )

    System.put_env("PATH", stand_ins)
    sudo_log = Path.join(ctx.home, "sudo.log")
    values = [ctx.tmux_log, ctx.sessions, sudo_log, "1", homes]
    Enum.each(Enum.zip(envs, values), fn {name, value} -> System.put_env(name, value) end)

    {:ok,
     %{start: ClaudeCode.start("conductor#31", "You are the Engineer of Card conductor#31.")}}
  end

  defthen ~r/^the Engineer starts with that folder, and its clone is in the home of its Card's Linux user, with no setting typed in iex\z/,
          _,
          %{start: start, folder: folder, home: home} do
    assert start == :ok
    assert Application.fetch_env!(:conductor, ClaudeCode)[:folder] == folder

    user_home = Path.join([home, "homes", "card-conductor-31"])
    clone = Path.join(user_home, "conductor-31")
    assert File.dir?(Path.join(clone, ".git"))

    projects = Jason.decode!(File.read!(Path.join(user_home, ".claude.json")))["projects"]
    assert projects[clone]["hasTrustDialogAccepted"] == true
  end

  # Scenario: The start command refuses with no token

  defgiven ~r/^no read token in the environment or in .env\z/, _, ctx do
    StartCommand.env_file(ctx, ["GITEA_REVIEWER_TOKEN=merge-31"])
    File.write!(ctx.sessions, "conductor\n")
    :ok
  end

  defthen ~r/^Conductor does not start, and the command names the missing variable and never its value\z/,
          _,
          %{code: code, out: out} = ctx do
    assert code != 0
    assert out =~ "GITEA_TOKEN"
    refute out =~ "merge-31"

    # The Conductor that runs keeps running: the command calls no tmux and builds nothing.
    assert StartCommand.lines(ctx.tmux_log) == []
    assert StartCommand.lines(ctx.mix_log) == []
    assert StartCommand.lines(ctx.sessions) == ["conductor"]
  end
end
