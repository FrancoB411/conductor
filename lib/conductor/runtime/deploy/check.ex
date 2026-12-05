defmodule Conductor.Runtime.Deploy.Check do
  @moduledoc """
  The check of Deploy. It is part of the work, so it runs only in the copy that holds the lock.

  Every `every` (60 s) the Poller runs `check/0`: it reads the newest master commit with `git ls-remote` through the
  Shell Adapter, and decides (`Conductor.Runtime.Deploy.Decision.decide/2`):

  - **idle:** master is the commit this copy runs.
  - **skip:** master is the commit in the failed-commit file, or a Deploy runs. The check reads the file each time,
    so the Owner deletes it to try a commit again, for example after a failure that was not the commit's fault.
  - **deploy:** the Deploy job runs in two parts under `Task.Supervisor`: `Standby.start/2` builds the commit in the
    free copy and starts it as the standby, and `Standby.smoke/3` waits for its smoke test.

  A standby that passed and still runs takes the lock: this copy deletes the failed-commit file, hands the lock over
  (`Lock.hand_over/0`), stops its work and exits. On any other end of the job (a failure, a crash, or a stop of this
  copy's work) the check stops the standby, so a standby never takes the lock later; a failure or a crash goes to the
  failed-commit file with its step and the end of the build log (`Deploy.Failed`), and this copy keeps working.

  The TechLead learns of a failed Deploy on its to-do list (conductor#213): at each check, and at once after a failure,
  the check hands the failed Deploy of the failed-commit file to the StateKeeper (`Deploy.Failed.report/0`). The file
  names one commit, and the StateKeeper keeps the newest Fact, so each failed commit gives one item, however often the
  check reads master at it. A StateKeeper that does not answer, as during its restart, gets the Fact at the next
  check.
  """

  use GenServer

  require Logger

  alias Conductor.Adapters.Shell
  alias Conductor.Runtime.Deploy.Copy
  alias Conductor.Runtime.Deploy.Decision
  alias Conductor.Runtime.Deploy.Failed
  alias Conductor.Runtime.Deploy.Lock
  alias Conductor.Runtime.Deploy.Standby

  @doc "Starts the check, as the work starts it. `jobs` is the `Task.Supervisor` of its Deploy jobs."
  @spec start_link(atom()) :: GenServer.on_start()
  def start_link(jobs), do: GenServer.start_link(__MODULE__, jobs, name: __MODULE__)

  @doc "One check of the Poller: reads master and acts on the decision, which it gives."
  @spec check() :: Decision.decision() | {:error, binary()}
  def check, do: GenServer.call(__MODULE__, :check, :infinity)

  @impl true
  def init(jobs) do
    # The stop of the work reaches terminate/2, which stops a standby that has not passed.
    Process.flag(:trap_exit, true)
    copy = Copy.current()
    {:ok, running} = Shell.head(Copy.dir(copy))
    {:ok, %{copy: copy, jobs: jobs, running: running, job: nil}}
  end

  @impl true
  def handle_call(:check, _from, state) do
    failed = Failed.report()

    case Shell.master(Copy.dir(state.copy)) do
      {:ok, master} ->
        known = %{
          running: state.running,
          failed: failed,
          job: state.job && state.job.commit
        }

        decision = Decision.decide(known, master)
        {:reply, decision, act(decision, state)}

      {:error, why} ->
        Logger.warning("deploy: master was not read: #{why}")
        {:reply, {:error, why}, state}
    end
  end

  @impl true
  def handle_info({ref, result}, %{job: %{ref: ref} = job} = state) do
    Process.demonitor(ref, [:flush])
    {:noreply, next(result, job, state)}
  end

  # The job crashed: the Deploy of its commit failed.
  def handle_info({:DOWN, ref, :process, _pid, reason}, %{job: %{ref: ref} = job} = state),
    do:
      {:noreply,
       next({:error, "the Deploy job", "the Deploy job crashed: #{inspect(reason)}"}, job, state)}

  # Each command that the Shell Adapter runs links a port to the check; with exits trapped, the port's normal end comes
  # as a message.
  def handle_info({:EXIT, port, :normal}, state) when is_port(port), do: {:noreply, state}

  # Exits are trapped, so any other message must not crash the check: it logs it, and the check goes on.
  def handle_info(message, state) do
    Logger.warning(
      "deploy: the check ignores a message it does not expect: #{inspect(message, limit: 10)}"
    )

    {:noreply, state}
  end

  @impl true
  def terminate(_reason, state), do: stop_standby(state.job)

  defp act({:deploy, commit}, state) do
    free = Copy.other(state.copy)
    Logger.info("deploy: #{state.copy} deploys #{commit} in #{free}")

    run(%{commit: commit, copy: free, pid: nil, ref: nil}, state, fn ->
      Standby.start(free, commit)
    end)
  end

  defp act(_idle_or_skip, state), do: state

  defp run(job, state, fun) do
    task = Task.Supervisor.async_nolink(state.jobs, fun)
    %{state | job: %{job | ref: task.ref}}
  end

  # The standby started: the second part waits for its smoke test.
  defp next({:ok, pid}, %{pid: nil} = job, state),
    do: run(%{job | pid: pid}, state, fn -> Standby.smoke(job.copy, job.commit, pid) end)

  # The smoke test failed: its step is the smoke test.
  defp next({:error, why}, job, state), do: next({:error, "smoke test", why}, job, state)

  defp next(:ok, job, state) do
    if Shell.alive?(job.pid) do
      Logger.info("deploy: #{job.commit} passed; #{state.copy} hands over the lock")

      Failed.clear()
      Lock.hand_over()
      %{state | job: nil}
    else
      next({:error, "smoke test", "the standby exited after its smoke test passed"}, job, state)
    end
  end

  defp next({:error, step, why}, job, state) do
    stop_standby(job)
    Failed.record(job.copy, job.commit, step, why)
    _failed = Failed.report()

    Logger.error(
      "deploy: #{job.commit} does not go live; #{state.copy} keeps working (#{Copy.failed_file()})"
    )

    %{state | job: nil}
  end

  defp stop_standby(%{pid: pid}) when is_integer(pid), do: Shell.stop(pid)
  defp stop_standby(_no_standby), do: :ok
end
