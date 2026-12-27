defmodule Conductor.Core.Facts.SensorRead do
  @moduledoc """
  A Fact of the end of one read of a pull Sensor (conductor#205; guides/architecture/loop-and-state.md, section 3): the
  Sensor and how its read ended. `Conductor.Inputs.SensorReads` sends one at the end of each read.

  - `sensor`: `:board`, `:engineers`, `:git_host`, `:measures` (conductor#722), `:capacity` (conductor#669), `:ci`
    (conductor#670), `:master_ci` (conductor#777), or `:ci_log` (conductor#341).
  - `result`: `:ok` for a read that ended, `:timeout` for a read that the Poller, or the CILog Sensor, stopped at its
    time limit, and `:error` for a read that crashed or got an error, such as from Gitea.

  The StateKeeper counts the failed reads of each Sensor in a row (`Conductor.Core.ToDo.put_read/2`), and names a Sensor
  with two or more on the Owner's to-do list as unreachable.
  """

  @type sensor ::
          :board | :engineers | :git_host | :measures | :capacity | :ci | :master_ci | :ci_log
  @type result :: :ok | :timeout | :error
  @type t :: %__MODULE__{sensor: sensor(), result: result()}

  @enforce_keys [:sensor, :result]
  defstruct [:sensor, :result]
end
