defmodule Conductor.Core.Lifecycle.Transitions.ReviewToDone do
  @moduledoc "Moves a Card from Review to Done when its pull request is merged (guides/architecture/card-lifecycle.md, section 3)."

  @behaviour Conductor.Core.Lifecycle.Transition

  alias Conductor.Core.Lifecycle.Checks.CodeReviewPassed
  alias Conductor.Core.Lifecycle.Checks.NoShortcuts
  alias Conductor.Core.Lifecycle.Checks.PullRequestMerged
  alias Conductor.Core.Lifecycle.Checks.Reversible
  alias Conductor.Core.Lifecycle.Checks.Shipped

  @impl true
  def from, do: :review

  # The Checks that are new in Review: a Card in Review passed each Check of BuildToReview already, so CI is green
  # (conductor#193, conductor#122). Reversible comes before the merge, so an Irreversible Card waits on the Owner's
  # merge (conductor#84). The code review comes before Reversible, so the Owner merges only reviewed code
  # (conductor#165). NoShortcuts comes before the code review, so no review runs while a tag that the Card fixes stays
  # (conductor#198). Shipped comes last, after the merge: it reads the merge commit, and the walk of a merged Card runs
  # it only to show its result, so it never keeps the Card out of Done (conductor#514).
  @impl true
  def checks, do: [NoShortcuts, CodeReviewPassed, Reversible, PullRequestMerged, Shipped]

  @doc "The one Check that the walk of a merged Card runs, after the merge, to show its result (conductor#514)."
  @spec after_merge() :: module()
  def after_merge, do: Shipped
end
