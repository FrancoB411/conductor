defmodule Conductor.Core.Lifecycle.Transitions.ReviewToDone do
  @moduledoc "Moves a Card from Review to Done when its pull request is merged (guides/architecture/card-lifecycle.md, section 3)."

  @behaviour Conductor.Core.Lifecycle.Transition

  alias Conductor.Core.Lifecycle.Checks.CodeReviewPassed
  alias Conductor.Core.Lifecycle.Checks.NoShortcuts
  alias Conductor.Core.Lifecycle.Checks.PullRequestMerged
  alias Conductor.Core.Lifecycle.Checks.Reversible

  @impl true
  def from, do: :review

  # The Checks that are new in Review: a Card in Review passed each Check of BuildToReview already, so CI is green
  # (conductor#193, conductor#122). Reversible comes before the merge, so an Irreversible Card waits on the Owner's
  # merge (conductor#84). The code review comes before Reversible, so the Owner merges only reviewed code
  # (conductor#165). NoShortcuts comes before the code review, so no review runs while a tag that the Card fixes stays
  # (conductor#198).
  @impl true
  def checks, do: [NoShortcuts, CodeReviewPassed, Reversible, PullRequestMerged]
end
