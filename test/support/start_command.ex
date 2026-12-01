defmodule Conductor.StartCommand do
  @moduledoc """
  Runs the start command (scripts/start.sh) in a temporary home, for the tests of conductor#31.

  The home holds its own session file and run copy, and the remote of master is a local bare repo with one commit.
  The stand-in `tmux` (test/fixtures/shell/tmux) records each call, the stand-in `mix`
  (test/fixtures/shell/build/mix) records each build, and the stand-in `nix` (test/fixtures/shell/nix/nix) records
  each devShell, so no real Conductor starts, no real session stops and no real devShell downloads its tools.
  """

  import ExUnit.Assertions, only: [assert: 1, assert: 2]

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
      work: work,
      master: String.trim(git!(["-C", work, "rev-parse", "HEAD"])),
      tmux_log: Path.join(tmp, "tmux.log"),
      sessions: Path.join(tmp, "sessions"),
      mix_log: Path.join(tmp, "mix.log"),
      nix_log: Path.join(tmp, "nix.log")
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
      "FAKE_NIX_LOG" => ctx.nix_log
    }

    System.cmd("make", ["--no-print-directory", "-C", dir, "start"],
      stderr_to_stdout: true,
      env: unset |> Map.merge(defaults) |> Map.merge(Map.new(env)) |> Enum.to_list()
    )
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

    for program <- ~w(bash env sh git mkdir seq sleep rm grep mv cat true),
        not File.exists?(Path.join(bin, program)),
        do: File.ln_s!(System.find_executable(program), Path.join(bin, program))

    bin
  end

  defp fixtures, do: Path.expand("test/fixtures/shell")

  @doc """
  Asserts that the start command exited 0 and built the run copy: `mix deps.get`, `compile` and `ecto.migrate`, in
  order. Returns the run copy.
  """
  def assert_built(%{code: code, out: out} = ctx) do
    assert code == 0, out
    run = run_dir(ctx)
    assert lines(ctx.mix_log) == ["#{run} deps.get", "#{run} compile", "#{run} ecto.migrate"]
    run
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
