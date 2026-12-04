defmodule Conductor.Core.Lifecycle.Transitions.ReviewToDone do
  @moduledoc "Moves a Card from Review to Done when its pull request is merged (guides/architecture/card-lifecycle.md, section 3)."

  @behaviour Conductor.Core.Lifecycle.Transition

  alias Conductor.Core.Lifecycle.CheckSteps.CIGreen
  alias Conductor.Core.Lifecycle.CheckSteps.CodeReviewPassed
  alias Conductor.Core.Lifecycle.CheckSteps.PullRequestMerged
  alias Conductor.Core.Lifecycle.CheckSteps.Reversible

  @impl true
  def from, do: :review

  # Reversible comes before the merge, so an Irreversible Card waits on the Owner's merge (conductor#84). The code
  # review comes after CI and before Reversible, so the Owner merges only reviewed code (conductor#165).
  # shortcut: [sc-e935e8a8] four CheckSteps, the walking skeleton; the upgrade path is conductor#122
  @impl true
  def check_steps, do: [CIGreen, CodeReviewPassed, Reversible, PullRequestMerged]
end
