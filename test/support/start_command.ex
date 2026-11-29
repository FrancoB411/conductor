defmodule Conductor.StartCommand do
  @moduledoc """
  Runs the start command (scripts/start.sh) in a temporary home, for the tests of conductor#31.

  The home holds its own session file and run copy, and the remote of master is a local bare repo with one commit.
  The stand-in `tmux` (test/fixtures/shell/tmux) records each call, and the stand-in `mix`
  (test/fixtures/shell/build/mix) records each build, so no real Conductor starts and no real session stops.
  """

  @names ~w(GITEA_URL GITEA_TOKEN GITEA_REVIEWER_TOKEN harness_gitea_tech_lead_token harness_gitea_reviewer_token
            ENGINEER_FOLDER BOARD_POLLER_ENABLED PORT)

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
      master: String.trim(git!(["-C", work, "rev-parse", "HEAD"])),
      tmux_log: Path.join(tmp, "tmux.log"),
      sessions: Path.join(tmp, "sessions"),
      mix_log: Path.join(tmp, "mix.log")
    }
    |> tap(&File.mkdir_p!(&1.home))
  end

  @doc "Writes the session file of `home` with `lines`, mode 600, as the harness's setup does."
  def session_file(%{home: home}, lines) do
    path = Path.join(home, ".config/dendral/session.env")
    File.mkdir_p!(Path.dirname(path))
    File.write!(path, Enum.map_join(lines, &"export #{&1}\n"))
    File.chmod!(path, 0o600)
  end

  @doc "Runs `make start` with the env vars of `env` and every GITEA_ and token name unset: `{output, exit code}`."
  def run(ctx, env \\ []) do
    fixtures = Path.expand("test/fixtures/shell")
    unset = Enum.map(@names, &{&1, nil})

    System.cmd("make", ["--no-print-directory", "start"],
      stderr_to_stdout: true,
      env:
        unset ++
          [
            {"HOME", ctx.home},
            {"PATH", "#{fixtures}:#{fixtures}/build:" <> System.get_env("PATH")},
            {"CONDUCTOR_REPO", ctx.origin},
            {"FAKE_TMUX_LOG", ctx.tmux_log},
            {"FAKE_TMUX_SESSIONS", ctx.sessions},
            {"FAKE_MIX_LOG", ctx.mix_log}
          ] ++ env
    )
  end

  @doc "The run copy of the start command in `home`."
  def run_dir(%{home: home}), do: Path.join(home, "conductor-run")

  @doc "The env vars the start command gives the new Conductor: the file that its tmux session reads first."
  # `env -i`: the shell starts with no env var of the test VM, so it never sees a real token.
  def conductor_env(ctx) do
    {out, 0} =
      System.cmd("env", ["-i", "bash", "-c", ~s(. "$0" && env -0), run_dir(ctx) <> ".env"])

    # A pipeline, not a `for` with a match among its filters: `cover` cannot compile that `for` again.
    out
    |> String.split(<<0>>, trim: true)
    |> Enum.map(&(&1 |> String.split("=", parts: 2) |> List.to_tuple()))
    |> Map.new()
    |> Map.take(@names)
  end

  @doc "The app config of config/config.exs and config/runtime.exs, as Conductor loads them with the env vars `env`."
  def config(env) do
    saved = Map.new(@names, &{&1, System.get_env(&1)})

    try do
      Enum.each(@names, &System.delete_env/1)
      System.put_env(env)

      Config.Reader.merge(
        Config.Reader.read!("config/config.exs", env: :dev),
        Config.Reader.read!("config/runtime.exs", env: :dev)
      )[:conductor]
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
end
