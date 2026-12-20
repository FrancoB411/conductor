defmodule Conductor.Start do
  @moduledoc """
  The logic of the start (ADR 0009, 0012, 0018, 0028 and the decisions of conductor#188 and conductor#622). The unit
  conductor runs `scripts/start.sh`, which runs `mix conductor.start`, so `run/1`, in the copy Blue,
  `~/conductor/blue`, in its devShell, when no copy of Conductor holds the lock (scripts/start.sh checks it first).
  `run/1` warns with no merge token and makes the Engineer folder. It checks that the program of the AI Coding Tool
  runs (`check_program/1`). A program that does not run stops the start, and the start names the setting and the
  program. It builds the release of Blue (`Conductor.Start.Release`), so a commit that does not build leaves the old
  Conductor running. It stops the `tmux` session `conductor` only, and waits at most `:wait_ms` for each old process to
  exit, so two Pollers never run at once. On the first start of Blue, it copies the database of the old run copy,
  `~/conductor-run/conductor_dev.db`, to DATABASE_PATH. Then it takes the secret key of the release, migrates with the
  release, writes the env file of the new session, mode 600 before any value goes in, so no token is an argument of a
  command, and starts the release in the new session. It stops at the first error.

  Each outside effect is an option that a test replaces: `:env` (default `System.get_env/0`), `:run` (default
  `~/conductor/blue`), `:cmd` (`(program, args) -> {output, exit code}`), `:build` and `:migrate` (each
  `(run copy, env) -> :ok | {:error, reason}`), `:program` (`(env) -> :ok | {:error, reason}`, default
  `check_program/1`), `:say` (prints one line), `:wait_ms` (default 15 000) and `:alive?` (default: `/proc/<pid>`
  exists; the CI image has no `kill` program). `:browser` (`(env) -> [line]`) has no default: `mix conductor.start`
  gives it `Conductor.Start.Browser.open/2` with the real tools, which opens the start page once Conductor started
  (conductor#363).

  **Bound:** the start writes three things. The Engineer folder: `ClaudeCode.Clone` and `ClaudeCode.Settings` state
  the bound of what it holds. The database, copied once from the old run copy: each module that owns a table states its
  bound. The env file, of a few KB (guides/architecture/capacity.md).

  **Remover:** the new session deletes the env file when it reads it, and the start deletes it when it fails.
  """

  alias Conductor.Start.EnvExample
  alias Conductor.Start.Release

  # The settings that the new session gets when they are set: the names of .env.example, the one list (conductor#328).
  # scripts/start.sh reads them from ~/conductor/.env, or the shell of make start sets them (conductor#115). A name of
  # no setting of .env.example never passes. CONDUCTOR_STANDBY never passes: make start starts no standby.
  @settings EnvExample.names() -- ["CONDUCTOR_STANDBY"]
  @no_merge "start: warning: GITEA_REVIEWER_TOKEN is not set. Conductor cannot merge."
  @nix ["--extra-experimental-features", "nix-command flakes", "develop"]
  # The new session reads the env file, deletes it, and runs the rest of its arguments.
  @source_env ["bash", "-c", ~S(. "$0" && rm -f "$0" && exec "$@")]
  @step_ms 500

  # Each path comes from the env of `make start` on the workstation (HOME, ENGINEER_FOLDER), never from a Card or a
  # user, so Sobelow's traversal finding does not apply.
  # sobelow_skip ["Traversal.FileModule"]
  @doc "Starts or restarts Conductor in the `tmux` session `conductor`: `:ok`, or `{:error, reason}` after it says it."
  @spec run(keyword()) :: :ok | {:error, String.t()}
  def run(opts) do
    o = options(opts)

    if blank?(o.env["GITEA_REVIEWER_TOKEN"]), do: o.say.(@no_merge)

    File.mkdir_p!(o.env["ENGINEER_FOLDER"])

    case start(o) do
      :ok ->
        {sha, 0} = o.cmd.("git", ["-C", o.run, "rev-parse", "--short", "HEAD"])
        at = "#{String.trim(sha)} of master in the tmux session conductor, port #{o.env["PORT"]}"
        o.say.("start: Conductor runs at #{at}.")
        o.say.("start: its log: #{Path.join(o.env["HOME"], "conductor/server-blue.log")}")
        Enum.each(o.browser.(o.env), o.say)
        :ok

      {:error, reason} = error ->
        File.rm(o.env_file)
        o.say.("start: " <> reason)
        error
    end
  end

  @doc """
  Checks that the program of the AI Coding Tool runs (conductor#622): the program that AI_TOOL_PROGRAM names, or
  `claude` on the PATH of `env`, run once with `--version`. Gives `:ok`, or `{:error, reason}` that names the setting
  and the program. The TechLead, each Engineer and each code review run this program.
  """
  @spec check_program(map()) :: :ok | {:error, String.t()}
  # The program comes from Conductor's settings file or the PATH of the workstation, never from a Card or a user.
  # sobelow_skip ["CI.System"]
  def check_program(env) do
    {name, named_by} =
      case present(env, "AI_TOOL_PROGRAM") do
        nil -> {"claude", "AI_TOOL_PROGRAM is not set, and no claude on PATH"}
        program -> {program, "AI_TOOL_PROGRAM names #{program}, and no such program runs"}
      end

    case :os.find_executable(to_charlist(name), to_charlist(env["PATH"] || "")) do
      false ->
        {:error,
         "#{named_by}. Set AI_TOOL_PROGRAM to the full path of the AI Coding Tool's program (.env.example). " <>
           "Conductor does not start."}

      path ->
        case System.cmd(to_string(path), ["--version"], stderr_to_stdout: true) do
          {_out, 0} ->
            :ok

          {out, code} ->
            {:error,
             "#{path} --version exited #{code}: #{String.trim(out)}. Check AI_TOOL_PROGRAM. Conductor does not start."}
        end
    end
  end

  # The steps of the start, in order, until the first error. The check of the program and the build come before the
  # stop, so a start that cannot run a session, or a commit that does not build, leaves the old Conductor running
  # (conductor#188, conductor#622).
  defp start(o) do
    with :ok <- o.program.(o.env),
         :ok <- o.build.(o.run, [{"MIX_ENV", "prod"}]),
         :ok <- stop(o),
         :ok <- move_database(o),
         {:ok, env} <- Release.secret_key_base(o.env),
         o = %{o | env: env},
         :ok <- o.migrate.(o.run, Map.to_list(o.env)),
         :ok <- write_env_file(o),
         do: new_session(o)
  end

  # The first start of the copy Blue (ADR 0028) finds no database at DATABASE_PATH. It copies the database of the old
  # run copy, after the old session stopped, so no Card walks from nothing and ObanUniqueJob keeps its history (ADR
  # 0011). The -wal and -shm files of SQLite go with it when they are there. A copy that fails starts nothing.
  # The paths come from HOME and DATABASE_PATH of the workstation, never from a Card or a user.
  # sobelow_skip ["Traversal.FileModule"]
  defp move_database(o) do
    db = o.env["DATABASE_PATH"]
    old = o.old_database

    if File.exists?(db) or not File.exists?(old) do
      :ok
    else
      File.mkdir_p(Path.dirname(db))

      case copy_files(old, db) do
        :ok ->
          o.say.("start: copied the database #{old} to #{db}.")
          :ok

        {:error, why} ->
          {:error,
           "the database #{old} was not copied to #{db}: #{:file.format_error(why)}. Conductor does not start."}
      end
    end
  end

  # Each file goes to a temporary name first. Only when every file is copied does each get its own name, the database
  # file last: so a copy that fails leaves no database at DATABASE_PATH, and the next start copies again.
  # sobelow_skip ["Traversal.FileModule"]
  defp copy_files(old, db) do
    suffixes = Enum.filter(["-wal", "-shm", ""], &File.exists?(old <> &1))

    with :ok <- each(suffixes, &File.cp(old <> &1, db <> &1 <> ".copy")),
         do: each(suffixes, &File.rename(db <> &1 <> ".copy", db <> &1))
  end

  # `fun` on each item, in order, until the first error.
  defp each(items, fun) do
    Enum.reduce_while(items, :ok, fn item, :ok ->
      case fun.(item) do
        :ok -> {:cont, :ok}
        {:error, why} -> {:halt, {:error, why}}
      end
    end)
  end

  defp options(opts) do
    o = Map.merge(defaults(), Map.new(opts))
    env = Map.get_lazy(o, :env, &System.get_env/0)
    run = Map.get(o, :run, Path.join(env["HOME"], "conductor/blue"))

    Map.merge(o, %{
      env: conductor_env(env),
      run: run,
      env_file: run <> ".env",
      old_database: Path.join(env["HOME"], "conductor-run/conductor_dev.db"),
      dev: ["nix" | @nix] ++ [run, "--command"],
      server: Release.server()
    })
  end

  # The program and its arguments are fixed strings of this module (tmux, git), never text of a Card or a user, so
  # Sobelow's command injection finding does not apply. The tests replace both real effects; the real start on the
  # workstation is their smoke test.
  # sobelow_skip ["CI.System"]
  defp defaults do
    %{
      # coveralls-ignore-start
      cmd: &System.cmd(&1, &2, stderr_to_stdout: true),
      build: &Release.build/2,
      migrate: &Release.migrate/2,
      # coveralls-ignore-stop
      program: &check_program/1,
      say: &IO.puts/1,
      wait_ms: 15_000,
      alive?: &File.exists?("/proc/#{&1}")
    }
  end

  # The env vars of the new Conductor: the copy Blue, its port, the one database of both copies, the default Engineer
  # folder, the Poller on (ADR 0028), and the server of the release on with its secret key (conductor#188).
  defp conductor_env(env) do
    folder = present(env, "ENGINEER_FOLDER") || Path.join(env["HOME"], "conductor-engineers")

    Map.merge(env, %{
      "PORT" => present(env, "PORT") || "4011",
      "ENGINEER_FOLDER" => folder,
      "BOARD_POLLER_ENABLED" => "true",
      "CONDUCTOR_COPY" => "blue",
      "DATABASE_PATH" =>
        present(env, "DATABASE_PATH") || Path.join(env["HOME"], "conductor/conductor.db"),
      "PHX_SERVER" => "true"
    })
  end

  # The value of `name`, or nil when it is empty: a copy of .env.example may hold `NAME=` (conductor#115).
  defp present(env, name), do: if(not blank?(env[name]), do: env[name])

  defp blank?(value), do: value in [nil, ""]

  # The path is the run copy's, from HOME, never from a Card or a user.
  # sobelow_skip ["Traversal.FileModule"]
  defp write_env_file(o) do
    names =
      Enum.uniq(
        ~w(PATH HOME PORT ENGINEER_FOLDER BOARD_POLLER_ENABLED CONDUCTOR_COPY DATABASE_PATH PHX_SERVER SECRET_KEY_BASE) ++
          Enum.reject(@settings, &blank?(o.env[&1]))
      )

    File.mkdir_p!(Path.dirname(o.env_file))
    File.write!(o.env_file, "")
    File.chmod!(o.env_file, 0o600)

    File.write!(
      o.env_file,
      Enum.map_join(names, &"export #{&1}='#{String.replace(o.env[&1], "'", ~S('\''))}'\n")
    )

    :ok
  end

  defp stop(o) do
    case o.cmd.("tmux", ~w(has-session -t =conductor)) do
      {_, 0} ->
        {panes, 0} = o.cmd.("tmux", ~w(list-panes -t =conductor -F) ++ ["\#{pane_pid}"])
        {_, 0} = o.cmd.("tmux", ~w(kill-session -t =conductor))

        # The first error stops the wait: no later process is asked.
        panes
        |> String.split()
        |> Enum.find_value(:ok, &with(:ok <- wait(o, &1, o.wait_ms), do: nil))

      _none ->
        :ok
    end
  end

  defp wait(o, pid, left) do
    cond do
      not o.alive?.(pid) ->
        :ok

      left <= 0 ->
        secs = div(o.wait_ms, 1000)

        {:error,
         "the old Conductor (process #{pid}) still runs #{secs} s after its session stopped. Conductor does not start."}

      true ->
        Process.sleep(min(@step_ms, left))
        wait(o, pid, left - @step_ms)
    end
  end

  defp new_session(o) do
    args = ~w(new-session -d -s conductor -c) ++ [o.run | @source_env] ++ [o.env_file | o.dev]

    case o.cmd.("tmux", args ++ o.server) do
      {_, 0} -> :ok
      {out, _} -> {:error, "tmux did not start the session conductor: #{String.trim(out)}"}
    end
  end
end
