defmodule Conductor.Inputs do
  @moduledoc """
  The API and the Sensors: the only ways into Conductor (guides/architecture/modules.md, section 1). The API
  (`Conductor.Inputs.API`) is its own top-level boundary, and calls the Sensors.

  Inputs may call Core, Runtime, the Adapters, the Authorizer, the Scope and the Prompts: `SessionStart` fills the
  text that each TechLead session gets at its start (conductor#204). A pull Sensor reads the OutsideWorld only through
  an Adapter (guides/architecture/boundary.md, rule 4).

  Its file name ends in `_modules.ex`, since its only job is to list modules: Credo's `ModuleDependencies` check
  leaves it out (docs/decisions/20261205042011-list-modules-by-one-pattern.md).
  """

  use Conductor.Boundaries.Declare,
    top_level?: true,
    deps: [
      {Conductor, :compile},
      Conductor.Core,
      Conductor.Runtime,
      Conductor.Adapters,
      Conductor.Authorizer,
      Conductor.Scope,
      Conductor.Prompts
    ],
    exports: [
      EngineerChoice,
      OutputScan,
      PageLoads,
      PollerPass,
      SensorReads,
      SessionStart,
      Sensors.Board,
      Sensors.CapacityHours,
      Sensors.CILog,
      Sensors.Clock,
      Sensors.DraftCards,
      Sensors.EngineerFiles,
      Sensors.EngineerState,
      Sensors.SessionEnd
    ]
end
