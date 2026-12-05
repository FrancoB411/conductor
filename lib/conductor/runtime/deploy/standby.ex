defmodule Conductor.Runtime.Deploy.Standby do
  @moduledoc """
  The Deploy job in two parts (guides/architecture/ui-and-operations.md, section 4). The copy that holds the lock runs
  each part under `Task.Supervisor`, and keeps the process id of the standby between them, so it stops the standby on
  any end of the job but a pass (`Conductor.Runtime.Deploy.Check`).

  - **`start/2`** puts a new master commit in the free copy, builds it as a release of `MIX_ENV=prod`, migrates, and
    starts it as the standby (conductor#188). It runs the steps of the config in the free copy's folder, all within
    `build_secs` (4 minutes): the `checkout` steps (fetch master, check out the commit), the `build` steps (get the
    deps, compile, build the assets and the release), and the `migrate` command (`bin/conductor eval
    "Conductor.Release.migrate()"`) on the one database of both copies. So the smoke test checks the new code on the
    new schema. Each migration only adds (guides/architecture/changing-code.md), so the copy that works keeps working
    when a later step or the smoke test fails. Each step's output goes to the build log of the copy, which the Deploy
    writes new; it deletes the old build log of the copy. Then it runs the `server` command of the config (the
    release's `bin/conductor start`) in the free copy, in a session of its own. Each step and the server get
    `CONDUCTOR_COPY`, `CONDUCTOR_STANDBY` (the commit), the copy's `PORT`, `MIX_ENV=prod` and `PHX_SERVER=true` on top
    of this copy's environment; the standby keeps DATABASE_PATH, so both copies use one database. The server alone
    also gets the secret of the tokens (`Conductor.Tokens.hand_over_env/0`), so a token signed before the Deploy works
    after it. The server's output goes to the build log, which rotates at `log_bytes` (10 MB).
  - **`smoke/3`** reads the copy's smoke file on the shared wait until it holds a result for the commit, the standby
    exits, or `smoke_secs` (5 minutes) end.

  **Bound:** the build log of a copy rotates at `log_bytes` (10 MB), so the two logs of a copy hold at most 20 MB.
  `Conductor.Runtime.Deploy.Copy` states the bound of every Deploy file (guides/architecture/capacity.md).

  **Remover:** each Deploy writes the build log of its copy new, and deletes the old build log of the copy.
  """

  alias Conductor.Adapters.Shell
  alias Conductor.Runtime.Deploy.Copy
  alias Conductor.Runtime.Deploy.Decision
  alias Conductor.Runtime.Deploy.Tester
  alias Conductor.Runtime.Poller
  alias Conductor.Tokens

  @doc "Builds `commit` in the free copy `copy`, and starts it as the standby: `{:ok, os_pid}` or `{:error, why}`."
  @spec start(Copy.t(), String.t()) :: {:ok, pos_integer()} | {:error, String.t()}
  # The paths come from the app's config, never from a Card or a user.
  # sobelow_skip ["Traversal.FileModule"]
  def start(copy, commit) do
    log = Copy.build_log(copy)
    File.write!(log, "Deploy of #{commit} in #{copy} (#{Copy.dir(copy)})\n")
    File.rm(Copy.old_build_log(copy))
    File.rm(Copy.smoke_file(copy))
    env = env(copy, commit)

    # Only the server gets the secret of the tokens, so a token signed before the Deploy works after it (conductor#97).
    # The server's output goes to the build log, which rotates at `log_bytes` (conductor#110).
    with :ok <- build(copy, commit, env, log) do
      Shell.start(
        Copy.config(:server),
        Copy.dir(copy),
        env ++ Tokens.hand_over_env(),
        log,
        Copy.config(:log_bytes)
      )
    end
  end

  defp env(copy, commit) do
    [
      {"CONDUCTOR_COPY", copy},
      {"CONDUCTOR_STANDBY", commit},
      {"PORT", "#{Copy.port(copy)}"},
      {"MIX_ENV", "prod"},
      {"PHX_SERVER", "true"}
    ]
  end

  # The log path comes from the app's config, never from a Card or a user.
  # sobelow_skip ["Traversal.FileModule"]
  defp build(copy, commit, env, log) do
    secs = Copy.config(:build_secs)
    deadline = System.monotonic_time(:second) + secs

    commit
    |> Decision.steps(Copy.config(:checkout), Copy.config(:build), Copy.config(:migrate))
    |> Enum.reduce_while(:ok, fn step, :ok ->
      left = deadline - System.monotonic_time(:second)

      result =
        if left > 0, do: Shell.run(step, Copy.dir(copy), env, left), else: {:error, :late, ""}

      {out, outcome} = outcome(result, step, secs)
      File.write!(log, "$ #{Enum.join(step, " ")}\n#{out}", [:append])
      if outcome == :ok, do: {:cont, :ok}, else: {:halt, outcome}
    end)
  end

  defp outcome({:ok, out}, _step, _secs), do: {out, :ok}

  defp outcome({:error, :late, out}, step, secs),
    do: {out, {:error, "the build took longer than #{secs} s (at #{Enum.join(step, " ")})"}}

  defp outcome({:error, code, out}, step, _secs),
    do: {out, {:error, "#{Enum.join(step, " ")} failed with exit #{code}:\n#{out}"}}

  @doc """
  Waits for the result of the smoke test of the standby `pid` of `commit` in `copy`: `:ok` when it passed, or
  `{:error, why}`.
  """
  @spec smoke(Copy.t(), String.t(), pos_integer()) :: :ok | {:error, String.t()}
  def smoke(copy, commit, pid) do
    secs = Copy.config(:smoke_secs)

    ended = fn ->
      if match?(%{commit: ^commit}, Tester.read(copy)) or not Shell.alive?(pid),
        do: :ok,
        else: {:error, :running}
    end

    _ = Poller.wait_until(ended, every: Copy.config(:wait_every), limit: secs * 1000)

    case Tester.read(copy) do
      %{commit: ^commit, result: :ok} -> :ok
      %{commit: ^commit, result: {:error, why}} -> {:error, "the smoke test failed: #{why}"}
      _none -> {:error, not_passed(Shell.alive?(pid), secs)}
    end
  end

  defp not_passed(true, secs), do: "the smoke test did not end in #{secs} s"
  defp not_passed(false, _secs), do: "the standby exited before its smoke test ended"

  @doc """
  Records that `commit` failed its Deploy: the failed-commit file holds the commit and the first `error_chars` (2,000)
  characters of `why`. A Deploy writes the file new, so it holds the last failed commit only.
  """
  @spec record_failed(String.t(), String.t()) :: :ok
  # The path comes from the app's config, never from a Card or a user.
  # sobelow_skip ["Traversal.FileModule"]
  def record_failed(commit, why),
    do:
      File.write!(
        Copy.failed_file(),
        Decision.failed_text(commit, why, Copy.config(:error_chars))
      )

  @doc "The commit that failed its last Deploy, from the failed-commit file, or nil."
  @spec failed() :: String.t() | nil
  # sobelow_skip ["Traversal.FileModule"]
  def failed do
    case File.read(Copy.failed_file()) do
      {:ok, text} -> text |> String.split("\n", parts: 2) |> hd()
      {:error, :enoent} -> nil
    end
  end
end
