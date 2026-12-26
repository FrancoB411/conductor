defmodule Conductor.Core.Events.MeasuresChanged do
  @moduledoc """
  The Event that the StateKeeper publishes when the Measures Sensor reads a new today `MeasureInputs` Fact
  (conductor#582). A new day, a new merge or a new line of the Owner in the TechLead chat log makes a new Fact
  (`Conductor.Core.Measures.changed/2`). The StateKeeper publishes `DependenciesChanged` at a changed Fact in the same
  way. The first read of the CI Sensor since the start gives one too, so that the charts of CI fill (conductor#732). The Event holds today's period. It goes to the subscribers only, such as the Progress page. The page loads its
  snapshot again and rolls its merged-today count. The Event picks no Command.
  """

  @type t :: %__MODULE__{period: String.t()}

  @enforce_keys [:period]
  defstruct [:period]
end
