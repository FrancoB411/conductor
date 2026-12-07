defmodule Conductor.Inputs.MeasuresPass do
  @moduledoc """
  One pass of the Measures Sensor at a fixed time, for the tests of conductor#94: the Clock sends the time, as
  `Conductor.Inputs.StopsPass` does, then the Measures Sensor reads and sends the inputs of each due period. It lives in
  the boundary of the Sensors, as `StopsPass` does (docs/decisions/0016-no-test-helpers-in-lib.md).
  """

  alias Conductor.Inputs.Sensors.Measures
  alias Conductor.Inputs.StopsPass

  @doc "Runs the pass at `now`, and waits for the StateKeeper to save the measures."
  @spec run(DateTime.t()) :: :ok
  def run(now) do
    :ok = StopsPass.run(now)
    :ok = Measures.read()
  end
end
