defmodule Conductor.Runtime.Deploy.Standby do
  @moduledoc """
  The Deploy job in two parts (guides/architecture/ui-and-operations.md, section 4). The copy that holds the lock runs
  each part under `Task.Supervisor`, and keeps the process id of the standby between them, so it stops the standby on
  any end of the job but a pass (`Conductor.Runtime.Deploy.Check`).

  - **`start/3`** puts a new master commit in the free copy, builds it as a release of `MIX_ENV=prod`, migrates, and
    starts it as the standby (conductor#188). It runs the steps of the config in the free copy's folder, all within
    `build_secs` (4 minutes): the `checkout` steps (fetch master, check out the commit), the `build` steps (get the
    deps, compile, build the assets and the release), and the `migrate` command (`bin/conductor eval
    "Conductor.Release.migrate()"`) on the one database of both copies. So the smoke test checks the new code on the
    new schema. Each migration only adds (guides/architecture/changing-code.md), so the copy that works keeps working
    when a later step or the smoke test fails. Each step's output goes to the build log of the copy, which the Deploy
    writes new; it deletes the old build log of the copy. Then it runs the `server` command of the config (the
    release's `bin/conductor start`) in the free copy, in a session of its own. Each step and the server get
    `CONDUCTOR_COPY`, `CONDUCTOR_STANDBY` (the commit), the copy's `PORT`, `MIX_ENV=prod` and `PHX_SERVER=true` on top
    of this copy's environment, with no `RELEASE_` variable of this copy (`env/2`, conductor#374); the standby keeps
    DATABASE_PATH, so both copies use one database. Both copies load one key, `~/conductor/secret-key-base`, which
    signs the tokens, so a token signed before the Deploy works after it (conductor#311). Logger of the server writes to the server log of the copy, which rotates at `log_bytes` (10 MB); the
    server's other output, before Logger starts and as it ends, goes to the build log (conductor#215).
  - **`smoke/4`** reads the copy's smoke file on the shared wait until it holds a result for the commit, the standby
    exits, or `smoke_secs` (5 minutes) end.

  **Out of time (conductor#783):** a part whose time limit ended gives `:late` in place of `:error`: the time that ran
  out says nothing about the commit, so Deploy tries the commit again (`Conductor.Runtime.Deploy.Decision.decide/2`).

  **A newer commit (conductor#214):** each part gets `moved?`, which tells if master moved past the commit. Each part
  asks it before each step of the build, before the start of the server, and on each read of the smoke wait, and gives
  `:stopped` when it is true. A step that runs ends first, so no command stops halfway, and a migration of the commit
  that ran stays: each migration only adds, and the Deploy of the newer commit runs its own.

  **Bound:** the build log of a copy keeps the last `log_bytes` (10 MB) of the build output.
  `Conductor.Runtime.Deploy.Copy` states the bound of every Deploy file (guides/architecture/capacity.md).

  **Remover:** each Deploy writes the build log of its copy new, and cuts it to its last `log_bytes` after each step.
  """

  alias Conductor.Adapters.Shell
  alias Conductor.Runtime.Deploy.Copy
  alias Conductor.Runtime.Deploy.Decision
  alias Conductor.Runtime.Deploy.Tester
  alias Conductor.Runtime.Poller

  @typedoc "Tells if master moved past the commit of the Deploy (conductor#214)."
  @type moved? :: (-> boolean())

  @doc "True while the standby `pid` runs."
  @spec alive?(pos_integer()) :: boolean()
  defdelegate alive?(pid), to: Shell

  @doc "Stops the standby `pid`."
  @spec stop(pos_integer()) :: :ok
  defdelegate stop(pid), to: Shell

  @doc """
  Builds `commit` in the free copy `copy`, and starts it as the standby: `{:ok, os_pid}`, `{:error, step, why}` with
  the part of the failed step: `checkout`, `build` or `migrate` (conductor#213), `{:late, step, why}` when the time of
  the build ran out in it (conductor#783), or `:stopped` when master moved before a step or before the start of the
  server (conductor#214).
  """
  @spec start(Copy.t(), String.t(), moved?()) ::
          {:ok, pos_integer()} | {:error | :late, String.t(), String.t()} | :stopped
  # The paths come from the app's config, never from a Card or a user.
  # sobelow_skip ["Traversal.FileModule"]
  def start(copy, commit, moved?) do
    log = Copy.build_log(copy)
    File.write!(log, "Deploy of #{commit} in #{copy} (#{Copy.dir(copy)})\n")
    File.rm(Copy.smoke_file(copy))
    env = env(copy, commit)

    # Logger of the server writes to the server log; its other output goes to the build log (conductor#215).
    with :ok <- build(copy, commit, env, log, moved?),
         :ok <- go_on(moved?, log) do
      Shell.start(Copy.config(:server), Copy.dir(copy), env, log)
    end
  end

  # The env of each build step and of the server of `copy` at `commit`, on top of this copy's environment. It unsets
  # each `RELEASE_` variable that the release script of this copy set, which `config/runtime.exs` names in
  # `release_env`: else the release script of the new copy boots with the `sys.config` of this copy, and a config
  # change reaches the live app one Deploy late (conductor#374).
  defp env(copy, commit) do
    Enum.map(Copy.config(:release_env), &{&1, nil}) ++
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
  defp build(copy, commit, env, log, moved?) do
    secs = Copy.config(:build_secs)
    deadline = System.monotonic_time(:second) + secs
    run = %{dir: Copy.dir(copy), env: env, log: log, secs: secs, deadline: deadline}

    commit
    |> Decision.steps(Copy.config(:checkout), Copy.config(:build), Copy.config(:migrate))
    |> Enum.reduce_while(:ok, fn {part, step}, :ok ->
      case go_on(moved?, log) do
        :ok -> step(part, step, run)
        :stopped -> {:halt, :stopped}
      end
    end)
  end

  # One step of the build, in the folder `run.dir`, within the time left until `run.deadline`.
  # sobelow_skip ["Traversal.FileModule"]
  defp step(part, step, run) do
    left = run.deadline - System.monotonic_time(:second)

    result =
      if left > 0, do: Shell.run(step, run.dir, run.env, left), else: {:error, :late, ""}

    {out, outcome} = outcome(result, step, run.secs)
    append(run.log, "$ #{Enum.join(step, " ")}\n#{out}")

    case outcome do
      :ok -> {:cont, :ok}
      {kind, why} -> {:halt, {kind, part, why}}
    end
  end

  # Appends `text` to the build log `log`, and keeps the last `log_bytes` of it, so a build that writes more output
  # keeps its end, where the error is (conductor#215).
  # sobelow_skip ["Traversal.FileModule"]
  defp append(log, text) do
    File.write!(log, text, [:append])
    max = Copy.config(:log_bytes)

    if File.stat!(log).size > max do
      all = File.read!(log)
      File.write!(log, binary_part(all, byte_size(all) - max, max))
    end

    :ok
  end

  # Master moved past the commit: the Deploy stops here, and says so in its build log (conductor#214).
  # sobelow_skip ["Traversal.FileModule"]
  defp go_on(moved?, log) do
    if moved?.() do
      File.write!(log, "master moved to a newer commit: this Deploy stops\n", [:append])
      :stopped
    else
      :ok
    end
  end

  defp outcome({:ok, out}, _step, _secs), do: {out, :ok}

  defp outcome({:error, :late, out}, step, secs),
    do: {out, {:late, "the build took longer than #{secs} s (at #{Enum.join(step, " ")})"}}

  # The output of the step is in the build log, whose end the failed-commit file keeps (conductor#213).
  defp outcome({:error, code, out}, step, _secs),
    do: {out, {:error, "#{Enum.join(step, " ")} failed with exit #{code}"}}

  @doc """
  Waits for the result of the smoke test of the standby `pid` of `commit` in `copy`: `:ok` when it passed,
  `{:error, why}` when it failed or the standby exited, `{:late, why}` when the standby still runs and gave no result in
  time (conductor#783), or `:stopped` when master moved past the commit (conductor#214), even after a pass, so the
  standby never takes the lock for an old commit.
  """
  @spec smoke(Copy.t(), String.t(), pos_integer(), moved?()) ::
          :ok | {:error | :late, String.t()} | :stopped
  def smoke(copy, commit, pid, moved?) do
    secs = Copy.config(:smoke_secs)

    ended = fn ->
      if match?(%{commit: ^commit}, Tester.read(copy)) or not Shell.alive?(pid) or moved?.(),
        do: :ok,
        else: {:error, :running}
    end

    _ = Poller.wait_until(ended, every: Copy.config(:wait_every), limit: secs * 1000)

    if moved?.(), do: :stopped, else: smoke_result(copy, commit, pid, secs)
  end

  defp smoke_result(copy, commit, pid, secs) do
    case Tester.read(copy) do
      %{commit: ^commit, result: :ok} -> :ok
      %{commit: ^commit, result: {:error, why}} -> {:error, "the smoke test failed: #{why}"}
      _none -> not_passed(Shell.alive?(pid), secs)
    end
  end

  defp not_passed(true, secs), do: {:late, "the smoke test did not end in #{secs} s"}
  defp not_passed(false, _secs), do: {:error, "the standby exited before its smoke test ended"}
end
