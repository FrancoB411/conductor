defmodule Conductor.Inputs.SensorRuns do
  @moduledoc """
  The read of each pull Sensor that its Poller runs (`Conductor.Inputs.PollerPass`, conductor#205). It left the
  PollerPass so each module stays within the limit of its dependencies (conductor#670).
  """

  alias Conductor.Inputs.Sensors.Board
  alias Conductor.Inputs.Sensors.Capacity
  alias Conductor.Inputs.Sensors.CI
  alias Conductor.Inputs.Sensors.Clock
  alias Conductor.Inputs.Sensors.Engineers
  alias Conductor.Inputs.Sensors.GitHost
  alias Conductor.Inputs.Sensors.MasterCI
  alias Conductor.Inputs.Sensors.Measures.FirstClock

  # The longest wait of a Measures read for the StateKeeper's first Clock Fact, in ms (conductor#685).
  @first_clock_wait 30_000

  @doc "The function that reads `sensor` once."
  @spec of(atom()) :: (-> term())
  def of(:board), do: &Board.read_all/0
  def of(:engineers), do: &Engineers.read_all/0
  def of(:git_host), do: &GitHost.read_dependencies/0
  def of(:measures), do: fn -> ended(FirstClock.read(@first_clock_wait)) end
  def of(:capacity), do: fn -> ended(Capacity.read()) end
  def of(:ci), do: fn -> ended(CI.read()) end
  def of(:master_ci), do: fn -> ended(MasterCI.read()) end
  def of(:clock), do: &Clock.read/0

  # A failed read ends its process with the reason, so the Poller sees a failed run. The Sensor logged the reason, and a
  # `:shutdown` exit logs no crash.
  defp ended({:error, reason}), do: exit({:shutdown, reason})
  defp ended(read), do: read
end
