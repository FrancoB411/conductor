defmodule Conductor.Runtime.Deploy.Check do
  @moduledoc """
  The check of Deploy. It is part of the work, so it runs only in the copy that holds the lock.

  Every `every` (60 s) the Poller runs `check/0`: it reads the newest master commit with `git ls-remote` through the
  Shell Adapter, and decides (`Conductor.Runtime.Deploy.Decision.decide/2`):

  - **idle:** master is the commit this copy runs.
  - **skip:** master is the commit that failed its last Deploy, or a Deploy runs.
  - **deploy:** a Deploy job (`Conductor.Runtime.Deploy.Standby.deploy/2`) runs under `Task.Supervisor`: it builds the
    commit in the free copy, starts it as the standby, and waits for its smoke test.

  A standby that passed takes the lock: this copy hands it over (`Lock.hand_over/0`), stops its work and exits. A
  Deploy that failed, or a job that crashed, keeps this copy working, and the commit goes to the failed-commit file
  (`Standby.record_failed/2`).
  """

  use GenServer

  require Logger

  alias Conductor.Adapters.Shell
  alias Conductor.Runtime.Deploy.Copy
  alias Conductor.Runtime.Deploy.Decision
  alias Conductor.Runtime.Deploy.Lock
  alias Conductor.Runtime.Deploy.Standby

  @doc "Starts the check, as the work starts it. `jobs` is the `Task.Supervisor` of its Deploy jobs."
  @spec start_link(atom()) :: GenServer.on_start()
  def start_link(jobs), do: GenServer.start_link(__MODULE__, jobs, name: __MODULE__)

  @doc "One check of the Poller: reads master and acts on the decision, which it gives."
  @spec check() :: Decision.decision() | {:error, String.t()}
  def check, do: GenServer.call(__MODULE__, :check, :infinity)

  @impl true
  def init(jobs) do
    copy = Copy.current()
    {:ok, running} = Shell.head(Copy.dir(copy))
    {:ok, %{copy: copy, jobs: jobs, running: running, failed: Standby.failed(), job: nil}}
  end

  @impl true
  def handle_call(:check, _from, state) do
    case Shell.master(Copy.dir(state.copy)) do
      {:ok, master} ->
        decision = Decision.decide(%{state | job: state.job && state.job.commit}, master)
        {:reply, decision, act(decision, state)}

      {:error, why} ->
        Logger.warning("deploy: master was not read: #{why}")
        {:reply, {:error, why}, state}
    end
  end

  @impl true
  def handle_info({ref, result}, %{job: %{ref: ref, commit: commit}} = state) do
    Process.demonitor(ref, [:flush])
    {:noreply, done(result, commit, %{state | job: nil})}
  end

  # The job crashed: the Deploy of its commit failed.
  def handle_info(
        {:DOWN, ref, :process, _pid, reason},
        %{job: %{ref: ref, commit: commit}} = state
      ) do
    crashed = {:error, "the Deploy job crashed: #{inspect(reason)}"}
    {:noreply, done(crashed, commit, %{state | job: nil})}
  end

  defp act({:deploy, commit}, state) do
    free = Copy.other(state.copy)
    Logger.info("deploy: #{state.copy} deploys #{commit} in #{free}")
    task = Task.Supervisor.async_nolink(state.jobs, fn -> Standby.deploy(free, commit) end)
    %{state | job: %{commit: commit, ref: task.ref}}
  end

  defp act(_idle_or_skip, state), do: state

  defp done(:ok, commit, state) do
    Logger.info(
      "deploy: the standby of #{commit} passed its smoke test; #{state.copy} hands over the lock"
    )

    Lock.hand_over()
    state
  end

  defp done({:error, why}, commit, state) do
    Standby.record_failed(commit, why)
    Logger.error("deploy: #{commit} does not go live; #{state.copy} keeps working. #{why}")
    %{state | failed: commit}
  end
end
