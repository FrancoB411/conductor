defmodule Conductor.Inputs do
  @moduledoc """
  The API and the Sensors: the only ways into Conductor (guides/architecture/modules.md, section 1). The API
  (`Conductor.Inputs.API`) is its own top-level boundary, and calls the Sensors; it declares its own deps, the
  Authorizer and the Scope among them.

  The Sensors and the Poller pass may call Core, Runtime and the Adapters. A pull Sensor reads the OutsideWorld only
  through an Adapter (guides/architecture/boundary.md, rule 4).
  """

  use Conductor.Boundaries.Declare,
    top_level?: true,
    deps: [
      {Conductor, :compile},
      Conductor.Core,
      Conductor.Runtime,
      Conductor.Adapters
    ],
    exports: [PollerPass, Sensors.Board, Sensors.Clock, Sensors.SessionEnd]
end
