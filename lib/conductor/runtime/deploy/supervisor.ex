defmodule Conductor.Runtime.Deploy.Supervisor do
  @moduledoc """
  The lock and the work of a copy of Conductor, as the app starts them. The work is the list of child specs that the
  app gives in `:work`: the StateKeeper, Oban and the board Poller.

  - **No copy** (`Copy.current/0` is nil: the tests, a PR preview, production on Coolify): no lock and no Deploy. The
    work starts at once, under the supervisor `Conductor.WorkSupervisor`.
  - **A copy** (`CONDUCTOR_COPY`): the Lock, the supervisor of the work, and the Poller that tries to take the lock
    every `take_every` (1 s). The work also holds the check of Deploy, its Poller every `every` (60 s), and the
    `Task.Supervisor` of its jobs. In a copy that a Deploy started, the first check comes after the watch time of
    RollBack (conductor#211). One fails, all stop: a Lock that stops stops its work.

  **The front door (conductor#132, docs/decisions/20261207030405-the-front-door-follows-the-lock.md):** the work of a
  copy also holds a second listener of the web plug `:front_door_plug` (the Endpoint), on the port `front_door` (4010).
  The work starts only after the copy takes the lock, and the hand-over stops the work before it lets go of the lock.
  So only the copy that holds the lock answers on the front door, and a caller asks one port whichever copy works. A
  Conductor with no copy, and a config with no `front_door` (the tests), opens no front door.
  """

  alias Conductor.Runtime.Deploy.Check
  alias Conductor.Runtime.Deploy.Copy
  alias Conductor.Runtime.Deploy.Lock
  alias Conductor.Runtime.Poller

  # The names of the processes; the Lock and the Check name themselves.
  @work :conductor_deploy_work
  @jobs :conductor_deploy_jobs

  @doc """
  The child spec of the lock and the work. `opts`: `:work`, the child specs of the work; `:stop`, the function that
  ends this copy with an exit code; and `:front_door_plug`, the plug that answers on the front door.
  """
  @spec child_spec(keyword()) :: Supervisor.child_spec()
  def child_spec(opts) do
    work = Keyword.fetch!(opts, :work)

    case Copy.current() do
      nil ->
        %{
          id: Conductor.WorkSupervisor,
          type: :supervisor,
          start:
            {Supervisor, :start_link,
             [work, [strategy: :one_for_one, name: Conductor.WorkSupervisor]]}
        }

      _copy ->
        lock(work ++ front_door(opts) ++ deploy(), Keyword.fetch!(opts, :stop))
    end
  end

  defp lock(work, stop) do
    children = [
      {DynamicSupervisor, name: @work, strategy: :one_for_one},
      {Lock, %{work: work, work_supervisor: @work, stop: stop}},
      Poller.child_spec(
        run: &Lock.take/0,
        every: Copy.config(:take_every),
        name: :conductor_deploy_take
      )
    ]

    %{
      id: __MODULE__,
      type: :supervisor,
      start: {Supervisor, :start_link, [children, [strategy: :one_for_all, name: __MODULE__]]}
    }
  end

  # The listener of the front door, on the loopback address only, as the port of each copy.
  defp front_door(opts) do
    case Copy.config(:front_door) do
      nil ->
        []

      port ->
        plug = Keyword.fetch!(opts, :front_door_plug)
        [{Bandit, plug: plug, scheme: :http, ip: {127, 0, 0, 1}, port: port}]
    end
  end

  defp deploy do
    [
      {Task.Supervisor, name: @jobs},
      # Its stop stops a standby that has not passed, which takes up to 6 s for a standby that ignores TERM.
      Supervisor.child_spec({Check, @jobs}, shutdown: 10_000),
      # A copy that a Deploy started checks master first after the watch time of RollBack (conductor#211): the old
      # copy still runs from the free folder until then, and takes the lock back when this copy crashes.
      Poller.child_spec(
        run: &Check.check/0,
        every: Copy.config(:every),
        first: if(Copy.config(:standby), do: Copy.config(:watch_secs) * 1000, else: 0),
        name: :conductor_deploy_check
      )
    ]
  end
end
