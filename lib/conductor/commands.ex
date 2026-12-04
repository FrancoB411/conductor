defmodule Conductor.Commands do
  @moduledoc """
  One module for each Command. A Command acts on the OutsideWorld only through an Adapter
  (guides/architecture/modules.md, section 3; guides/architecture/boundary.md, rule 5).

  The Commands may call the Adapters, the Authorizer and the Scope.
  """

  use Conductor.Boundaries.Declare,
    top_level?: true,
    deps: [{Conductor, :compile}, Conductor.Adapters, Conductor.Authorizer, Conductor.Scope],
    exports: [
      FreshStart,
      MergePullRequest,
      MoveCard,
      RedrawRoadmap,
      ReportChange,
      ReportDelay,
      ShowState,
      StartEngineer,
      StopEngineer,
      TellEngineer,
      WriteSettings
    ]
end
