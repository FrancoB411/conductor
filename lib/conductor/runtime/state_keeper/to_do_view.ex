defmodule Conductor.Runtime.StateKeeper.ToDoView do
  @moduledoc """
  The helper of `StateKeeper.ToDoRecorder` that reads the to-do list of a Role (`Conductor.Core.ToDo`), with the
  reads of each pull Sensor. Only the ToDoRecorder calls it. It left `StateKeeper.StopView` (conductor#587), so each
  module stays within the limit of its dependencies.

  A read that fails gives `:error`; the helper of the table logs it, and the next Clock Fact tries again.
  """

  alias Conductor.Core.ToDo
  alias Conductor.Runtime.StateKeeper.StopTable

  @typedoc "The Role of a to-do list."
  @type role :: ToDo.role()

  @typedoc "One item of a to-do list."
  @type item ::
          ToDo.item() | ToDo.deploy_item() | ToDo.sensor_item() | ToDo.unsigned_item()

  @typedoc "The last result and the failed reads in a row of each pull Sensor, for the Owner's list (conductor#205)."
  @type sensor_reads :: ToDo.sensor_reads()

  @doc "Puts the result of one read of a pull Sensor into `reads` (`Conductor.Core.ToDo.put_read/2`, conductor#205)."
  @spec put_read(sensor_reads(), %{sensor: atom(), result: atom()}) :: sensor_reads()
  defdelegate put_read(reads, read), to: ToDo

  @typedoc """
  What the StopRecorder keeps for the items of no Stop: the last failed Deploy, the reads of each pull Sensor, and the
  comments of each Card with no valid signature (conductor#760).
  """
  @type kept :: %{
          required(:deploy_failed) => map() | nil,
          required(:sensors) => sensor_reads(),
          required(:unsigned) => %{binary() => [pos_integer()]},
          optional(atom()) => term()
        }

  @doc """
  The to-do list of `role` (`Conductor.Core.ToDo`): the unreachable Sensors (conductor#205), the last failed Deploy
  (conductor#213) and the comments with no valid signature (conductor#760) of `kept` first, then the open Stops at
  `now`, the time of the last Clock Fact; no Stop before the first one. `:error` when the read fails.
  """
  @spec to_do(DateTime.t() | nil, kept(), role()) :: {:ok, [item()]} | :error
  def to_do(now, kept, role) do
    with {:ok, items} <- stop_items(now, role),
         do:
           {:ok,
            ToDo.sensors(kept.sensors, role) ++
              ToDo.deploy(kept.deploy_failed, role) ++ ToDo.unsigned(kept.unsigned, role) ++ items}
  end

  defp stop_items(nil, _role), do: {:ok, []}

  defp stop_items(now, role) do
    with {:ok, open} <- StopTable.open(), do: {:ok, ToDo.for_role(Map.values(open), role, now)}
  end
end
