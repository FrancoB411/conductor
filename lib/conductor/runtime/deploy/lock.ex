defmodule Conductor.Runtime.Deploy.Lock do
  @moduledoc """
  The lock that decides which copy of Conductor does the work (guides/architecture/ui-and-operations.md, section 4):
  the lock file, `<home>/lock/conductor.lock`, held with `flock` through the Shell Adapter. The kernel frees it when
  the copy that holds it exits or crashes.

  The work is the StateKeeper, Oban, the board Poller and the check of Deploy (`Conductor.Runtime.Deploy.Supervisor`).
  A copy starts its work only after it takes the lock, so two copies never run a reconcile or an Oban queue at once.
  The copy that takes the lock writes its name and its commit into the lock file, so the start command can name the
  copy that works.

  The Lock tries to take the lock file on the Poller, every `take_every` (1 s), until it gets it. A standby
  (`CONDUCTOR_STANDBY`, the commit that a Deploy started it for) first runs its smoke test
  (`Conductor.Runtime.Deploy.Tester`), and only after it passed tries to take the lock. A standby that fails its smoke
  test exits.

  The Lock migrates nothing: the Deploy migrates before the standby starts, so the smoke test runs on the new schema
  (`Conductor.Runtime.Deploy.Standby`, conductor#188).

  The hand-over (`hand_over/1`) stops the work first, so Oban lets its running jobs end in its grace period. Then the
  Lock lets go of the lock file. A `flock` that ends while the copy holds the lock stops the Lock, and its supervisor
  stops the work with it.

  **RollBack (conductor#211, docs/decisions/20261205201009-rollback-in-the-old-copy.md):** after the hand-over, the old
  copy watches the new copy for `watch_secs` (5 minutes) on the same Poller, and does no work
  (`Conductor.Runtime.Deploy.RollBack`). When the new copy crashes in that time, the old copy takes the lock back, and
  starts its work again on its own commit. When the watch time passes, the old copy exits with the `:stop` function
  that the app gives (`System.stop/1`).

  **Bound:** one lock file of one line, after any number of Deploys (guides/architecture/capacity.md).

  **Remover:** none needed: the copy that takes the lock writes the file again.
  """

  use GenServer

  require Logger

  alias Conductor.Adapters.Shell
  alias Conductor.Runtime.Deploy.Copy
  alias Conductor.Runtime.Deploy.RollBack
  alias Conductor.Runtime.Deploy.Tester

  @doc """
  Starts the Lock of this copy, as `Conductor.Runtime.Deploy.Supervisor` starts it. `opts`: `:work`, the child specs
  of the work; `:work_supervisor`, the `DynamicSupervisor` that the work starts under; `:stop`, the function that ends
  this copy with an exit code.
  """
  @spec start_link(map()) :: GenServer.on_start()
  def start_link(opts), do: GenServer.start_link(__MODULE__, opts, name: __MODULE__)

  @doc "One try of the Poller: a standby runs its smoke test first; a copy that waits tries to take the lock."
  @spec take() :: :ok
  def take, do: GenServer.call(__MODULE__, :take, :infinity)

  @doc """
  Hands the lock over to the new copy `new`: stops the work, lets go of the lock file, and watches `new` for the watch
  time. This copy ends when the watch time passes, or takes the lock back when `new` crashes in it (RollBack).
  """
  @spec hand_over(RollBack.new_copy()) :: :ok
  def hand_over(new), do: GenServer.cast(__MODULE__, {:hand_over, new})

  @impl true
  def init(opts) do
    copy = Copy.current()
    standby = Copy.config(:standby)
    {:ok, sha} = Shell.head(Copy.dir(copy))

    {:ok,
     Map.merge(opts, %{
       copy: copy,
       commit: sha,
       standby: standby,
       holder: nil,
       watch: nil,
       status: if(standby, do: :testing, else: :waiting)
     })}
  end

  @impl true
  def handle_call(:take, _from, state) do
    state = try_take(state)
    {:reply, :ok, state}
  end

  @impl true
  def handle_cast({:hand_over, new}, %{status: :holding} = state) do
    for {_id, pid, _type, _modules} <- DynamicSupervisor.which_children(state.work_supervisor),
        do: :ok = DynamicSupervisor.terminate_child(state.work_supervisor, pid)

    :ok = Shell.unlock(state.holder)
    watch = RollBack.watch(new)

    Logger.info(
      "deploy: #{state.copy} stopped its work, let go of the lock, and watches #{new.copy} for #{watch.secs} s"
    )

    {:noreply, watch(%{state | holder: nil, status: :watching, watch: watch})}
  end

  # The flock of the lock file ended while this copy holds the lock: the Lock stops, and the work stops with it.
  @impl true
  def handle_info({holder, {:exit_status, code}}, %{holder: holder} = state),
    do: {:stop, {:lock_lost, "the flock of #{Copy.lock_file()} exited #{code}"}, state}

  defp try_take(%{status: :testing} = state) do
    case Tester.run(state.copy, state.standby) do
      :ok ->
        Logger.info("deploy: #{state.copy} passed its smoke test; it waits for the lock")

        try_take(%{state | status: :waiting})

      {:error, why} ->
        Logger.error("deploy: #{state.copy} failed its smoke test: #{why}; it exits")

        state.stop.(1)
        %{state | status: :failed}
    end
  end

  defp try_take(%{status: :waiting} = state) do
    case Shell.lock(Copy.lock_file()) do
      {:ok, holder} ->
        work(%{state | holder: holder, status: :holding})

      {:error, :held} ->
        state

      {:error, why} ->
        Logger.error("deploy: #{state.copy} holds no lock: #{why}")
        state
    end
  end

  defp try_take(%{status: :watching} = state), do: watch(state)

  defp try_take(state), do: state

  # One look of the old copy at the new copy, in the watch time after the hand-over (RollBack, conductor#211).
  defp watch(state) do
    case RollBack.look(state.watch) do
      {:ended, _watch} ->
        Logger.info(
          "deploy: #{state.watch.new.copy} ran past the watch time; #{state.copy} exits"
        )

        state.stop.(0)
        %{state | status: :released, watch: nil}

      {:try, watch} ->
        take_back(%{state | watch: watch})

      {:wait, watch} ->
        %{state | watch: watch}
    end
  end

  defp take_back(state) do
    case Shell.lock(Copy.lock_file()) do
      {:ok, holder} ->
        why = RollBack.record(state.watch, state.copy, state.commit)
        Logger.error("deploy: #{state.watch.new.commit} does not stay live: #{why}")
        work(%{state | holder: holder, status: :holding, watch: nil})

      {:error, :held} ->
        state

      {:error, why} ->
        Logger.error("deploy: #{state.copy} cannot watch the lock: #{why}")
        state
    end
  end

  # The path comes from the app's config, never from a Card or a user.
  # sobelow_skip ["Traversal.FileModule"]
  defp work(state) do
    File.write!(Copy.lock_file(), "#{state.copy} #{state.commit}\n")

    work = %{
      id: :work,
      type: :supervisor,
      start: {Supervisor, :start_link, [state.work, [strategy: :one_for_one]]}
    }

    {:ok, _pid} = DynamicSupervisor.start_child(state.work_supervisor, work)
    Logger.info("deploy: #{state.copy} holds the lock at #{state.commit} and does the work")
    state
  end
end
