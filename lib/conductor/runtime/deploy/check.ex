defmodule Conductor.Runtime.Deploy.Check do
  @moduledoc """
  The check of Deploy. It is part of the work, so it runs only in the copy that holds the lock.

  Every `every` (60 s) the Poller runs `check/0`. In a copy that a Deploy started, the first check comes after
  `watch_secs` (5 minutes), when the old copy no longer watches it from the free folder (RollBack, conductor#211). The
  check takes the newest master commit whose CI passed (`Decision.newest_green/2`, conductor#777), from the commits of
  master that the MasterCI Sensor sent to the StateKeeper. Below, "master" is that commit. A commit with a running or a
  red CI never goes live. Before the first read of the Sensor, master is the commit that this copy runs. The check decides
  (`Conductor.Runtime.Deploy.Decision.decide/2`):

  - **idle:** master is the commit this copy runs.
  - **skip:** master is the commit in the failed-commit file, or the commit of the Deploy that runs. The check reads
    the file each time, so the Owner deletes it to try a commit again, for example after a failure that was not the
    commit's fault. A commit that only ran out of time gets its next try with no help, at most three in all
    (conductor#783).
  - **replace:** a Deploy of an older commit runs (conductor#214). The check keeps the newest master it read, and the
    job asks it before each step, so the Deploy stops at its next step: before a build step, before the start of the
    standby, or on its smoke wait, whose last read comes before the hand-over. The check then stops the standby,
    records no failure, and decides again at once, so a Deploy of the newest master starts with no wait.
  - **hand-over:** a Deploy whose hand-over started ends it (conductor#214). The check asks the Lock to hand over, and
    runs until the Lock stops the work. A check in that time reads no master and gives `:skip`, so it starts no
    Deploy in the copy that takes the lock. The new copy reads master on its first check and deploys the newer commit.
  - **deploy:** the Deploy job runs in two parts under `Task.Supervisor`: `Standby.start/3` builds the commit in the
    free copy and starts it as the standby, and `Standby.smoke/4` waits for its smoke test.

  A standby that passed and still runs takes the lock: this copy deletes the failed-commit file, hands the lock over
  (`Lock.hand_over/1`), stops its work, and watches the new copy for the watch time (RollBack, conductor#211). On any
  other end of the job (a failure, a crash, or a stop of this copy's work) the check stops the standby, so a standby
  never takes the lock later; a failure or a crash goes to the failed-commit file with its step and the end of the
  build log (`Deploy.Failed`), and this copy keeps working.

  The TechLead learns of a Deploy that failed for good on its to-do list (conductor#213, conductor#783): at each check,
  and at once after a failure, the check hands the failed Deploy of the failed-commit file to the StateKeeper
  (`Deploy.Failed.report/0`). The file
  names one commit, and the StateKeeper keeps the newest Fact, so each failed commit gives one item, however often the
  check reads master at it. A StateKeeper that does not answer, as during its restart, gets the Fact at the next
  check.
  """

  use GenServer

  require Logger

  alias Conductor.Runtime.Deploy.Copy
  alias Conductor.Runtime.Deploy.Decision
  alias Conductor.Runtime.Deploy.Failed
  alias Conductor.Runtime.Deploy.Lock
  alias Conductor.Runtime.Deploy.Standby
  alias Conductor.Runtime.StateKeeper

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
    {:ok, running} = Copy.commit(copy)
    {:ok, %{copy: copy, jobs: jobs, running: running, job: nil, master: nil, handed_over: false}}
  end

  @impl true
  # The hand-over started: the check decides nothing, and the new copy deploys a newer master (conductor#214).
  def handle_call(:check, _from, %{handed_over: true} = state), do: {:reply, :skip, state}

  def handle_call(:check, _from, state) do
    case master(state.running) do
      {:ok, master} ->
        {decision, state} = decide(%{state | master: master})
        {:reply, decision, state}

      {:error, why} ->
        # Each check hands the failed Deploy to the StateKeeper, also when master was not read.
        _failed = Failed.report()
        Logger.warning("deploy: master was not read: #{why}")
        {:reply, {:error, why}, state}
    end
  end

  def handle_call(:master, _from, state), do: {:reply, state.master, state}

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

  # The newest master commit whose CI passed, or the error of a StateKeeper that does not answer, as during its restart.
  defp master(running) do
    {:ok, Decision.newest_green(StateKeeper.master_commits(Copy.config(:repo)), running)}
  catch
    :exit, reason -> {:error, "the StateKeeper did not answer: #{inspect(reason, limit: 5)}"}
  end

  # Decides on the newest master that the check read, and acts on the decision.
  defp decide(state) do
    known = %{running: state.running, failed: Failed.report(), job: state.job && state.job.commit}
    decision = Decision.decide(known, state.master)
    {decision, act(decision, state)}
  end

  defp act({:deploy, commit}, state) do
    free = Copy.other(state.copy)
    Logger.info("deploy: #{state.copy} deploys #{commit} in #{free}")

    run(%{commit: commit, copy: free, pid: nil, ref: nil, stops: false}, state, fn ->
      Standby.start(free, commit, moved?(commit))
    end)
  end

  # The job stops at its next step; the check logs it once.
  defp act({:replace, master}, %{job: %{stops: false} = job} = state) do
    Logger.info("deploy: master moved to #{master}; the Deploy of #{job.commit} stops")
    %{state | job: %{job | stops: true}}
  end

  defp act(_idle_or_skip, state), do: state

  defp run(job, state, fun) do
    task = Task.Supervisor.async_nolink(state.jobs, fun)
    %{state | job: %{job | ref: task.ref}}
  end

  # The standby started: the second part waits for its smoke test.
  defp next({:ok, pid}, %{pid: nil} = job, state),
    do:
      run(%{job | pid: pid}, state, fn ->
        Standby.smoke(job.copy, job.commit, pid, moved?(job.commit))
      end)

  # Master moved: the Deploy stops with no failure, and the check decides again on the newest master (conductor#214).
  defp next(:stopped, job, state) do
    stop_standby(job)
    Logger.info("deploy: the Deploy of #{job.commit} stopped; master is #{state.master}")
    {_decision, state} = decide(%{state | job: nil})
    state
  end

  # The smoke test failed, or gave no result in time: its step is the smoke test.
  defp next({:error, why}, job, state), do: next({:error, "smoke test", why}, job, state)
  defp next({:late, why}, job, state), do: next({:late, "smoke test", why}, job, state)

  defp next(:ok, job, state) do
    if Standby.alive?(job.pid) do
      Logger.info("deploy: #{job.commit} passed; #{state.copy} hands over the lock")

      Failed.clear()
      Lock.hand_over(%{copy: job.copy, commit: job.commit, pid: job.pid})
      %{state | job: nil, handed_over: true}
    else
      next({:error, "smoke test", "the standby exited after its smoke test passed"}, job, state)
    end
  end

  defp next({:error, step, why}, job, state), do: failed(:failed, step, why, job, state)
  defp next({:late, step, why}, job, state), do: failed(:out_of_time, step, why, job, state)

  defp failed(kind, step, why, job, state) do
    stop_standby(job)
    Failed.record(job.copy, job.commit, step, why, kind)
    _failed = Failed.report()

    Logger.error(
      "deploy: #{job.commit} does not go live; #{state.copy} keeps working (#{Copy.failed_file()})"
    )

    %{state | job: nil}
  end

  # Tells the job of `commit` if master moved past it: the job asks the check for the newest master it read, which is
  # nil before its first read.
  defp moved?(commit),
    do: fn -> GenServer.call(__MODULE__, :master, :infinity) not in [nil, commit] end

  defp stop_standby(%{pid: pid}) when is_integer(pid), do: Standby.stop(pid)
  defp stop_standby(_no_standby), do: :ok
end
