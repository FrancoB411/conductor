defmodule Conductor.StartCommand do
  @moduledoc """
  Runs the start command in a temporary home, for the tests of conductor#31, conductor#39 and conductor#43.

  The start command has two parts. `run/3` runs `make start` (scripts/start.sh, the bootstrap), and `start/2` runs
  `Conductor.Start.run/1`, the logic of `mix conductor.start`, with the env vars that the bootstrap gave the Mix task.
  The home holds Conductor's own `.env` (`~/conductor/.env`) and run copy, and the remote of master is a local bare repo with one commit.
  The stand-in `tmux` (test/fixtures/shell/tmux) records each call, the stand-in `mix`
  (test/fixtures/shell/build/mix) records each build and saves the env vars of `mix conductor.start`, and the stand-in
  `nix` (test/fixtures/shell/nix/nix) records each devShell, so no real Conductor starts, no real session stops and no
  real devShell downloads its tools.
  """

  import ExUnit.Assertions, only: [assert: 1, assert: 2]

  alias Config.Reader

  # The settings with no default, besides the read token, that each start of a test gets from its .env.
  @settings ~w(CONDUCTOR_OWNER=the-owner GITEA_URL=http://git.test:3000 GITEA_ORG=acme GITEA_PROJECT=Board
               ENGINEER_REPO_BASE=ssh://git@git.test/acme)

  # The names of Conductor's settings, and the harness's token names, which Conductor must never read (conductor#115):
  # each run unsets them all, so no value of the shell that runs the tests reaches a scenario.
  @names ~w(GITEA_URL GITEA_TOKEN GITEA_REVIEWER_TOKEN GITEA_ORG GITEA_PROJECT ENGINEER_REPO_BASE CONDUCTOR_OWNER
            ENGINEER_FOLDER BOARD_POLLER_ENABLED PORT CONDUCTOR_COPY CONDUCTOR_STANDBY DATABASE_PATH
            PHX_SERVER PHX_HOST SECRET_KEY_BASE POOL_SIZE DNS_CLUSTER_QUERY GITEA_WEBHOOK_SECRET CONDUCTOR_REPO
            NO_CI_STARTED_AFTER
            harness_gitea_tech_lead_token harness_gitea_reviewer_token)

  @doc "A new home in `tmp`: the remote of master with one commit, and the files of the two stand-ins."
  def home(tmp) do
    origin = Path.join(tmp, "origin/conductor.git")
    work = Path.join(tmp, "work")
    git!(["init", "--quiet", "--bare", "--initial-branch=master", origin])
    git!(["clone", "--quiet", origin, work])
    File.write!(Path.join(work, "README.md"), "conductor\n")
    git!(["-C", work, "add", "README.md"])
    git!(["-C", work | ~w(-c user.name=t -c user.email=t@t commit --quiet -m one)])
    git!(["-C", work, "push", "--quiet", "origin", "master"])

    %{
      home: Path.join(tmp, "home"),
      origin: origin,
      work: work,
      master: String.trim(git!(["-C", work, "rev-parse", "HEAD"])),
      tmux_log: Path.join(tmp, "tmux.log"),
      sessions: Path.join(tmp, "sessions"),
      mix_log: Path.join(tmp, "mix.log"),
      mix_env: Path.join(tmp, "mix.env"),
      panes: Path.join(tmp, "panes"),
      nix_log: Path.join(tmp, "nix.log")
    }
    |> tap(&File.mkdir_p!(&1.home))
  end

  @doc """
  Writes Conductor's `.env` in the Conductor home of `home`, `~/conductor/.env`, mode 600: the `NAME=value` lines of
  `lines`, after `CONDUCTOR_OWNER` and the Git host of a test, which a later line of `lines` replaces.
  """
  def env_file(%{home: home}, lines) do
    path = env_path(home)
    File.mkdir_p!(Path.dirname(path))
    File.write!(path, Enum.map_join(@settings ++ lines, &(&1 <> "\n")))
    File.chmod!(path, 0o600)
  end

  @doc "The path of Conductor's `.env` in `home`."
  def env_path(%{home: home}), do: env_path(home)
  def env_path(home), do: Path.join(home, "conductor/.env")

  @doc """
  Runs `make start` in the folder `dir` with the env vars of `env` and every GITEA_ and token name unset:
  `{output, exit code}`. The stand-ins come first on PATH, the stand-in `nix` too, so no test runs a real devShell.
  """
  def run(ctx, env \\ [], dir \\ File.cwd!()) do
    unset = Map.new(@names, &{&1, nil})

    defaults = %{
      "HOME" => ctx.home,
      "PATH" => Enum.join(stand_ins() ++ ["#{fixtures()}/nix", System.get_env("PATH")], ":"),
      "CONDUCTOR_REPO" => ctx.origin,
      "FAKE_TMUX_LOG" => ctx.tmux_log,
      "FAKE_TMUX_SESSIONS" => ctx.sessions,
      "FAKE_MIX_LOG" => ctx.mix_log,
      "FAKE_MIX_ENV" => ctx.mix_env,
      "FAKE_NIX_LOG" => ctx.nix_log
    }

    System.cmd("make", ["--no-print-directory", "-C", dir, "start"],
      stderr_to_stdout: true,
      env: unset |> Map.merge(defaults) |> Map.merge(Map.new(env)) |> Enum.to_list()
    )
  end

  @doc """
  Runs `make start` (`run/3`), then, when it passes, the Mix task's logic (`start/2`): `%{out, code, started}`, with
  `started` nil when `make start` fails.
  """
  def make_start(ctx, env \\ [], dir \\ File.cwd!(), opts \\ []) do
    {out, code} = run(ctx, env, dir)
    %{out: out, code: code, started: if(code == 0, do: start(ctx, opts))}
  end

  @doc """
  Runs `Conductor.Start.run/1` as `mix conductor.start` runs it in the run copy: with the env vars that start.sh gave
  the stand-in `mix`, the stand-in `tmux`, a build of the release that writes `<run copy> release` to the mix log,
  and a migration that writes `<run copy> migrate` there, and a stand-in `systemctl` and `loginctl` that change no
  systemd (`boot_tools/2`), and a browser step that opens nothing. `opts` replace the options of the run, such as `:wait_ms` or `:env`; `:linger` is the
  lingering that the stand-in `loginctl` gives, `"yes"` by default. It gives `%{result, said, calls, systemctl,
  loginctl}`: the result, each line the run said, each command it ran, as `[program | args]`, and the arguments of each
  `systemctl --user` and each `loginctl`.
  """
  def start(ctx, opts \\ []) do
    test = self()
    {linger, opts} = Keyword.pop(opts, :linger, "yes")
    result = Conductor.Start.run(Keyword.merge(start_options(ctx, test, linger), opts))
    boot = received(:start_boot)

    %{
      result: result,
      said: received(:start_said),
      calls: received(:start_cmd),
      systemctl: for({:systemctl, args} <- boot, do: args),
      loginctl: for({:loginctl, args} <- boot, do: args)
    }
  end

  # The options of `start/2`: each outside effect a stand-in that reports to `test`.
  defp start_options(ctx, test, linger) do
    tools = boot_tools(linger, &send(test, {:start_boot, &1}))

    tmux_env = [
      {"FAKE_TMUX_LOG", ctx.tmux_log},
      {"FAKE_TMUX_SESSIONS", ctx.sessions},
      {"FAKE_TMUX_PANES", ctx.panes}
    ]

    cmd = fn program, args ->
      send(test, {:start_cmd, [program | args]})

      case program do
        "tmux" -> System.cmd("#{fixtures()}/tmux", args, env: tmux_env, stderr_to_stdout: true)
        _ -> System.cmd(program, args, stderr_to_stdout: true)
      end
    end

    [
      env: env_of(File.read!(ctx.mix_env)),
      cmd: cmd,
      build: fn run, _env -> File.write!(ctx.mix_log, "#{run} release\n", [:append]) end,
      migrate: fn run, _env -> File.write!(ctx.mix_log, "#{run} migrate\n", [:append]) end,
      say: &send(test, {:start_said, &1}),
      boot: &Conductor.Start.Boot.at_start(&1, tools),
      browser: fn _env -> [] end
    ]
  end

  @doc """
  A stand-in `systemctl --user` and `loginctl` for `Conductor.Start.Boot`, which change no systemd of the machine. Each
  passes. `loginctl` gives `linger` as the lingering of the user. `report` gets `{:systemctl, args}` or
  `{:loginctl, args}` for each call.
  """
  def boot_tools(linger \\ "yes", report \\ fn _call -> :ok end) do
    %{
      systemctl: fn args ->
        report.({:systemctl, args})
        {"", 0}
      end,
      loginctl: fn args ->
        report.({:loginctl, args})
        {linger <> "\n", 0}
      end
    }
  end

  defp received(tag) do
    receive do
      {^tag, item} -> [item | received(tag)]
    after
      0 -> []
    end
  end

  @doc "The folders of the stand-in `tmux` and `mix`."
  def stand_ins, do: [fixtures(), "#{fixtures()}/build"]

  @doc "The folder of the stand-in `nix`."
  def stand_in_nix, do: "#{fixtures()}/nix"

  @doc """
  The PATH of a machine with the base tools of the start command and git only: a folder of links to them, next to the
  home. It holds no Elixir, no tmux and no nix.
  """
  def machine_path(%{home: home}) do
    bin = Path.join(Path.dirname(home), "bin")
    File.mkdir_p!(bin)

    for program <- ~w(bash env sh git mkdir chmod flock seq sleep rm grep mv cat true),
        not File.exists?(Path.join(bin, program)),
        do: File.ln_s!(System.find_executable(program), Path.join(bin, program))

    bin
  end

  defp fixtures, do: Path.expand("test/fixtures/shell")

  @doc """
  Asserts that the start command exited 0, and that the run copy ran `mix deps.get`, `mix conductor.start`, the build
  of its release and its migration, in order. Returns the run copy.
  """
  def assert_built(%{code: code, out: out} = ctx) do
    assert code == 0, out
    run = run_dir(ctx)

    assert lines(ctx.mix_log) == [
             "#{run} deps.get",
             "#{run} conductor.start",
             "#{run} release",
             "#{run} migrate"
           ]

    run
  end

  @doc """
  The server command that the start runs in the tmux session, as one line: the release's in config/config.exs
  (conductor#188), the stand-in copy of config/test.exs in the tests.
  """
  def server,
    do: Enum.join(Application.fetch_env!(:conductor, Conductor.Runtime.Deploy)[:server], " ")

  @doc """
  Asserts that the start made one tmux session, which runs the server in the devShell `develop` (the arguments of the
  stand-in `nix` before the run copy) of the run copy `run`. Returns its `new-session` line.
  """
  def assert_server_in_dev_shell(ctx, develop, run) do
    assert [new] = Enum.filter(lines(ctx.tmux_log), &(&1 =~ "new-session"))
    assert String.ends_with?(new, "nix #{develop} #{run} --command #{server()}")
    new
  end

  @doc "The run copy of the start command in `home`: the copy Blue (conductor#40)."
  def run_dir(%{home: home}), do: Path.join(home, "conductor/blue")

  @doc "The env vars the start command gives the new Conductor: the file that its tmux session reads first."
  # `env -i`: the shell starts with no env var of the test VM, so it never sees a real token.
  def conductor_env(ctx) do
    {out, 0} =
      System.cmd("env", ["-i", "bash", "-c", ~s(. "$0" && env -0), run_dir(ctx) <> ".env"])

    out |> env_of() |> Map.take(@names)
  end

  # The env vars of the output of `env -0`, as a map.
  # A pipeline, not a `for` with a match among its filters: `cover` cannot compile that `for` again.
  defp env_of(out) do
    out
    |> String.split(<<0>>, trim: true)
    |> Enum.map(&(&1 |> String.split("=", parts: 2) |> List.to_tuple()))
    |> Map.new()
  end

  @doc """
  The app config of config/config.exs and config/runtime.exs, as Conductor loads them in the Mix env `mix_env` with
  the env vars `env`.
  """
  def config(env, mix_env \\ :dev), do: all_config(env, mix_env)[:conductor]

  @doc "The config of every app, Logger too, as `config/2` loads it."
  def all_config(env, mix_env) do
    # HOME too: a copy reads ~/conductor/.env at its boot, and no test may read the .env of the real home. With no
    # HOME in `env`, the home is a folder that is not there.
    names = ["HOME" | @names]
    saved = Map.new(names, &{&1, System.get_env(&1)})

    try do
      Enum.each(@names, &System.delete_env/1)
      System.put_env("HOME", "/nonexistent/conductor-test-home")
      System.put_env(env)

      Reader.merge(
        Reader.read!("config/config.exs", env: mix_env),
        Reader.read!("config/runtime.exs", env: mix_env)
      )
    after
      Enum.each(saved, fn
        {name, nil} -> System.delete_env(name)
        {name, value} -> System.put_env(name, value)
      end)
    end
  end

  @doc "The lines of a log or sessions file, or `[]` when the file is not there."
  def lines(path) do
    case File.read(path) do
      {:ok, text} -> String.split(text, "\n", trim: true)
      {:error, :enoent} -> []
    end
  end

  defp git!(args) do
    {out, 0} = System.cmd("git", args, stderr_to_stdout: true)
    out
  end

  @doc """
  The settings of a systemd unit file: each key with its values, in order. A line that ends with `\\` goes on, and
  comments and section headers are left out.
  """
  def unit_settings(unit) do
    unit
    |> String.replace("\\\n", " ")
    |> String.split("\n")
    |> Enum.reject(&(&1 =~ ~r/^\s*(#|;|\[|$)/))
    |> Enum.map(&String.split(&1, "=", parts: 2))
    |> Enum.group_by(&hd/1, &String.trim(List.last(&1)))
  end
end
