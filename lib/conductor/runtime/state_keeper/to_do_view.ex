defmodule Conductor.Runtime.StateKeeper.ToDoView do
  @moduledoc """
  The helper of `StateKeeper.ToDoRecorder` that reads the to-do list of a Role (`Conductor.Core.ToDo`), with the
  reads of each pull Sensor. Only the ToDoRecorder calls it. It left `StateKeeper.StopView` (conductor#587), so each
  module stays within the limit of its dependencies.

  A read that fails gives `:error`; the helper of the table logs it, and the next Clock Fact tries again.
  """

  alias Conductor.Core.Capacity.Crossings
  alias Conductor.Core.ToDo
  alias Conductor.Runtime.StateKeeper.CiRecorder
  alias Conductor.Runtime.StateKeeper.StopTable

  @typedoc "The Role of a to-do list."
  @type role :: ToDo.role()

  @typedoc "One item of a to-do list."
  @type item ::
          ToDo.item()
          | ToDo.deploy_item()
          | ToDo.master_item()
          | ToDo.sensor_item()
          | ToDo.capacity_item()
          | ToDo.unsigned_item()

  @typedoc "The last result and the failed reads in a row of each pull Sensor, for the Owner's list (conductor#205)."
  @type sensor_reads :: ToDo.sensor_reads()

  @doc "Puts the result of one read of a pull Sensor into `reads` (`Conductor.Core.ToDo.put_read/2`, conductor#205)."
  @spec put_read(sensor_reads(), %{sensor: atom(), result: atom()}) :: sensor_reads()
  defdelegate put_read(reads, read), to: ToDo

  @typedoc "The state of each capacity signal, for the TechLead's list (`Conductor.Core.Capacity.Crossings`, conductor#669)."
  @type capacity :: Crossings.kept()

  @doc "Puts the capacity signals of `fact` into `kept` (`Conductor.Core.Capacity.Crossings.put/2`)."
  @spec put_capacity(capacity(), map()) :: {capacity(), [struct()]}
  defdelegate put_capacity(kept, fact), to: Crossings, as: :put

  @typedoc "The runs of CI and the state of each signal of CI (`StateKeeper.CiRecorder`, conductor#670)."
  @type ci :: CiRecorder.t()

  @doc "What to keep of CI before its first Fact (`StateKeeper.CiRecorder.new/0`)."
  @spec new_ci() :: ci()
  defdelegate new_ci(), to: CiRecorder, as: :new

  @doc "Puts the runs of `fact` into `kept` at `now` (`StateKeeper.CiRecorder.put/3`)."
  @spec put_ci(ci(), map(), DateTime.t() | nil) :: {ci(), [struct()]}
  defdelegate put_ci(kept, fact, now), to: CiRecorder, as: :put

  @doc "What the CI Sensor must know before a read (`StateKeeper.CiRecorder.held/2`)."
  @spec ci_held(ci(), DateTime.t() | nil) :: CiRecorder.held()
  defdelegate ci_held(kept, now), to: CiRecorder, as: :held

  @doc "The last 24 hours of CI (`StateKeeper.CiRecorder.hours/2`, conductor#732)."
  @spec ci_hours(ci(), DateTime.t() | nil) :: map()
  defdelegate ci_hours(kept, now), to: CiRecorder, as: :hours

  @typedoc """
  What a list reads of what the StopRecorder keeps: the time of the last Clock Fact, the last failed Deploy, the reads of
  each pull Sensor, the state of each capacity signal (conductor#669), what it keeps of CI (conductor#670), the newest
  commits of master of each repo (conductor#777), and the
  comments of each Card with no valid signature (conductor#760).
  """
  @type stops :: %{
          required(:now) => DateTime.t() | nil,
          required(:deploy_failed) => map() | nil,
          required(:sensors) => sensor_reads(),
          required(:capacity) => capacity(),
          required(:ci) => ci(),
          required(:masters) => %{binary() => list()},
          required(:unsigned) => %{binary() => [pos_integer()]},
          optional(atom()) => term()
        }

  @doc """
  The to-do list of `role` (`Conductor.Core.ToDo`) from `stops`: the unreachable Sensors (conductor#205), the last
  failed Deploy (conductor#213), each red master (conductor#777), the capacity signals of the machines (conductor#669) and of CI (conductor#670), and the
  comments with no valid signature (conductor#760) first, then the open Stops at `now`, the time of the last Clock Fact;
  no Stop before the first one. `:error` when the read fails.
  """
  @spec to_do(stops(), role()) :: {:ok, [item()]} | :error
  def to_do(%{now: now} = stops, role) do
    with {:ok, items} <- stop_items(now, role),
         do:
           {:ok,
            ToDo.sensors(stops.sensors, role) ++
              ToDo.deploy(stops.deploy_failed, role) ++
              ToDo.red_master(stops.masters, role) ++
              ToDo.capacity(Map.merge(stops.capacity, stops.ci.signals), role) ++
              ToDo.unsigned(stops.unsigned, role) ++ items}
  end

  defp stop_items(nil, _role), do: {:ok, []}

  defp stop_items(now, role) do
    with {:ok, open} <- StopTable.open(), do: {:ok, ToDo.for_role(Map.values(open), role, now)}
  end
end
