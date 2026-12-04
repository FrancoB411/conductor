defmodule Conductor.Commands do
  @moduledoc """
  One module for each Command. A Command acts on the OutsideWorld only through an Adapter
  (guides/architecture/modules.md, section 3; guides/architecture/boundary.md, rule 5).

  The Commands may call the Adapters, the Authorizer and the Scope, and the pure functions that Core exports: the
  ReviewCode Command judges the Reviewer's answer with `Conductor.Core.CodeReview` (conductor#165).
  """

  use Conductor.Boundaries.Declare,
    top_level?: true,
    deps: [
      {Conductor, :compile},
      Conductor.Adapters,
      Conductor.Authorizer,
      Conductor.Core,
      Conductor.Scope
    ],
    exports: [
      FreshStart,
      MergePullRequest,
      MoveCard,
      RedrawRoadmap,
      ReportChange,
      ReviewCode,
      ReportDelay,
      ShowState,
      StartEngineer,
      StopEngineer,
      TellEngineer,
      WriteSettings
    ]
end
