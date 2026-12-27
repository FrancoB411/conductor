defmodule Conductor.Core do
  @moduledoc """
  The pure functions that calculate decisions: the lifecycle, the CommandPicker, the Facts and the Events
  (guides/architecture/modules.md, section 5).

  Core calls no Adapter, no Sensor and no shell command (guides/architecture/boundary.md, rule 9). Core calls no other
  group: it runs no Command, so it never asks the Authorizer (rule 2).

  Its file name ends in `_modules.ex`, since its only job is to list modules: Credo's `ModuleDependencies` check
  leaves it out (docs/decisions/20261205042011-list-modules-by-one-pattern.md).
  """

  use Conductor.Boundaries.Declare,
    top_level?: true,
    deps: [{Conductor, :compile}],
    # The Events and the Facts are structs that pass between the groups, so Core exports each of them (Boundary's mass
    # export, as for Ecto schemas).
    exports: [
      {CodeReview, :all},
      CardSpec,
      CILog,
      CommandNames,
      CommandPicker,
      # ObanUniqueJob keys each fix Command with `Fingerprinter.key/2`: Lynx models no SHA-256, so the CommandPicker
      # cannot hash (conductor#574).
      Fingerprinter,
      Reasons,
      Lifecycle,
      Approval,
      Capacity,
      Capacity.Crossings,
      CapacityCharts,
      CiCatalog,
      Stops,
      CommandResults,
      # The laws of conductor#491 read the last step of the Rules of the Stops (test/laws/support/stops_laws.ex).
      Stops.Known,
      Work,
      EngineerState,
      Refusals,
      FailedCommands,
      ReplyScan,
      ToDo,
      ToDoReads,
      RefactorList,
      PunchList,
      Measures,
      SecondCI,
      OwnerTime,
      Roadmap,
      EngineerLimit,
      Shortcuts,
      Epic,
      {Events, :all},
      {Facts, :all}
    ]
end
