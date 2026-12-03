defmodule Conductor.Inputs do
  @moduledoc """
  The API and the Sensors: the only ways into Conductor (guides/architecture/modules.md, section 1). The API
  (`Conductor.Inputs.API`) is its own top-level boundary, and calls the Sensors.

  Inputs may call Core, Runtime, the Adapters, the Authorizer and the Scope. A pull Sensor reads the OutsideWorld only through
  an Adapter (guides/architecture/boundary.md, rule 4).
  """

  use Conductor.Boundaries.Declare,
    top_level?: true,
    deps: [
      {Conductor, :compile},
      Conductor.Core,
      Conductor.Runtime,
      Conductor.Adapters,
      Conductor.Authorizer,
      Conductor.Scope
    ],
    exports: [Sensors.Board, Sensors.Clock, Sensors.GitHost]
end
