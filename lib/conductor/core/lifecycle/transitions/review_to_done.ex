defmodule Conductor.Core.Lifecycle.Transitions.ReviewToDone do
  @moduledoc "Moves a Card from Review to Done when its pull request is merged (guides/architecture/card-lifecycle.md, section 3)."

  @behaviour Conductor.Core.Lifecycle.Transition

  alias Conductor.Core.Lifecycle.Checks.PullRequestMerged
  alias Conductor.Core.Lifecycle.Checks.Shipped

  @impl true
  def from, do: :review

  # The Checks that are new in Review: a Card in Review passed each Check of BuildToReview already, so CI is green
  # (conductor#193, conductor#122), and the code review passed its newest commit, so the Owner merges only reviewed
  # code (conductor#165, conductor#630). BuildToReview holds Reversible, before MasterCurrent, so an Irreversible Card
  # reaches Review only after the Owner's grant of its merge (conductor#84, conductor#652). Shipped comes last, after
  # the merge: it reads the merge commit, and the walk of a merged Card runs it only to show its result, so it never
  # keeps the Card out of Done (conductor#514).
  @impl true
  def checks, do: [PullRequestMerged, Shipped]

  @doc "The one Check that the walk of a merged Card runs, after the merge, to show its result (conductor#514)."
  @spec after_merge() :: module()
  def after_merge, do: Shipped
end
