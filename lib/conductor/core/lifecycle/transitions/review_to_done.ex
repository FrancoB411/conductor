defmodule Conductor.Core.Lifecycle.Transitions.ReviewToDone do
  @moduledoc "Moves a Card from Review to Done when its pull request is merged (guides/architecture/card-lifecycle.md, section 3)."

  @behaviour Conductor.Core.Lifecycle.Transition

  alias Conductor.Core.Lifecycle.Checks.CIGreen
  alias Conductor.Core.Lifecycle.Checks.CodeReviewPassed
  alias Conductor.Core.Lifecycle.Checks.NoShortcuts
  alias Conductor.Core.Lifecycle.Checks.PullRequestMerged
  alias Conductor.Core.Lifecycle.Checks.Reversible

  @impl true
  def from, do: :review

  # Reversible comes before the merge, so an Irreversible Card waits on the Owner's merge (conductor#84). The code
  # review comes after CI and before Reversible, so the Owner merges only reviewed code (conductor#165). NoShortcuts
  # comes before the code review, so no review runs while a tag that the Card fixes stays (conductor#198).
  # shortcut: [sc-e935e8a8] four Checks, the walking skeleton; the upgrade path is conductor#122
  @impl true
  def checks, do: [CIGreen, NoShortcuts, CodeReviewPassed, Reversible, PullRequestMerged]
end
