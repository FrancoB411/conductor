defmodule Conductor.Core.ProofWide do
  @moduledoc "Proof for conductor#23 only: a module that depends on 11 other modules (ModuleDependencies)."

  @doc "The 11 modules that this module depends on."
  @spec parts() :: [module()]
  def parts do
    [
      Conductor.Core.Events.CardChanged,
      Conductor.Core.Lifecycle,
      Conductor.Core.CommandPicker,
      Conductor.Core.Lifecycle.CheckSteps.PullRequestOpen,
      Conductor.Core.Lifecycle.CheckSteps.MovedIntoBuild,
      Conductor.Core.Lifecycle.CheckStep,
      Conductor.Core.Facts.Column,
      Conductor.Core.Lifecycle.Transitions.DraftToBuild,
      Conductor.Core.Lifecycle.CheckSteps.PullRequestMerged,
      Conductor.Core.Lifecycle.Transition,
      Conductor.Core.Facts.PullRequest
    ]
  end
end
