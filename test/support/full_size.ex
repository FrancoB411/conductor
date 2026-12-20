defmodule Conductor.FullSize do
  @moduledoc """
  Fills a new StateKeeper to the size of 1,000 Card runs (guides/architecture/capacity.md), for the tests of the load
  work of each page and of the work budget (conductor#603, conductor#611): the Action log and the Stops of 1,000 ended
  runs (`Conductor.Runtime.Storage.FullRuns`), 12 open and 30 shipped milestones
  (`Conductor.MilestoneWorld.full_size/1`), and 5 running Engineers.

  `start/1` starts a new StateKeeper and the Board, then fills them. `fill/1` fills the StateKeeper and the Board that
  the test started. Each one is a macro, as the `setup` of a case template is: it runs in the test, which may call
  each helper of the tests. A function here would cross the boundaries of those helpers.
  """

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.BoardActions
  alias Conductor.Inputs.EngineerRuns
  alias Conductor.MilestoneWorld
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.Storage.FullRuns

  @running Enum.map(1..5, &"conductor##{60_300 + &1}")

  @doc "The Cards of the 5 running Engineers."
  @spec running() :: [String.t()]
  def running, do: @running

  @doc """
  Fills the StateKeeper and the Board with the data of 1,000 Card runs that ended before `t0`. The test holds the
  sandbox of the database, and started a new StateKeeper and the Board.
  """
  defmacro fill(t0) do
    quote do
      MilestoneWorld.record(MilestoneWorld.full_size(unquote(t0)))
      for card <- unquote(__MODULE__).running(), do: Fake.add_card(card)

      EngineerRuns.run(
        unquote(__MODULE__).running(),
        unquote(t0),
        &BoardActions.drag_into_build/1
      )

      FullRuns.insert(unquote(t0))
    end
  end

  @doc """
  Starts a new StateKeeper and the Board, and fills them with the data of 1,000 Card runs that ended before `t0`
  (`fill/1`). The test holds the sandbox of the database.
  """
  defmacro start(t0) do
    quote do
      :ok = Supervisor.terminate_child(Conductor.WorkSupervisor, StateKeeper)

      {:ok, _pid} =
        Supervisor.restart_child(Conductor.WorkSupervisor, StateKeeper)

      {:ok, _board} = BoardActions.start_board()
      unquote(__MODULE__).fill(unquote(t0))
    end
  end
end
