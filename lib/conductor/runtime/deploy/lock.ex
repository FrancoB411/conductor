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

  The copy that takes the lock runs its migrations on the one database of both copies, before it starts its work
  (conductor#109). So a failed build or smoke test leaves the database as the copy that works knows it, and the old
  copy has stopped its work when the schema changes. The smoke test runs on the schema before the migrations.
  `Conductor.Runtime.Deploy.Migrations` runs them. A copy whose migrations fail writes the commit and the error to the
  failed-commit file, lets go of the lock and exits. No copy works then. `make start` checks out master and runs the
  same migration, so only a fixed commit on master brings Conductor back (ADR 0038, item 4).

  The hand-over (`hand_over/0`) stops the work first, so Oban lets its running jobs end in its grace period. Then the
  Lock lets go of the lock file, and the copy exits with the `:stop` function that the app gives (`System.stop/1`). A
  `flock` that ends while the copy holds the lock stops the Lock, and its supervisor stops the work with it.
  """

  use GenServer

  require Logger

  alias Conductor.Adapters.Shell
  alias Conductor.Runtime.Deploy.Copy
  alias Conductor.Runtime.Deploy.Migrations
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

  @doc "Hands the lock over: stops the work, lets go of the lock file, and ends this copy."
  @spec hand_over() :: :ok
  def hand_over, do: GenServer.cast(__MODULE__, :hand_over)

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
       status: if(standby, do: :testing, else: :waiting)
     })}
  end

  @impl true
  def handle_call(:take, _from, state) do
    state = try_take(state)
    {:reply, :ok, state}
  end

  @impl true
  def handle_cast(:hand_over, %{status: :holding} = state) do
    for {_id, pid, _type, _modules} <- DynamicSupervisor.which_children(state.work_supervisor),
        do: :ok = DynamicSupervisor.terminate_child(state.work_supervisor, pid)

    :ok = Shell.unlock(state.holder)
    Logger.info("deploy: #{state.copy} stopped its work, let go of the lock, and exits")
    state.stop.(0)
    {:noreply, %{state | holder: nil, status: :released}}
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
        hold(%{state | holder: holder, status: :holding})

      {:error, :held} ->
        state

      {:error, why} ->
        Logger.error("deploy: #{state.copy} holds no lock: #{why}")
        state
    end
  end

  defp try_take(state), do: state

  defp hold(state) do
    case Migrations.run(state.commit) do
      :ok ->
        work(state)

      {:error, why} ->
        Logger.error(
          "deploy: #{state.copy} holds the lock, and its migrations failed: #{why}; it exits"
        )

        :ok = Shell.unlock(state.holder)
        state.stop.(1)
        %{state | holder: nil, status: :failed}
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
