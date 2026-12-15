defmodule Conductor.Core.Lifecycle.Checks.CodeReviewPassed do
  @moduledoc """
  Passes when Conductor's code review passed the newest commit of the Card's pull request against the Card and the
  guides (conductor#165; guides/architecture/validation-and-review.md, section 5). It waits on outside work: while no review of that
  commit exists, its fix Command runs the review (`:review_code`), once for each commit, and once more for each request
  to run it again (conductor#322). It gives Wait while no review of that commit exists, and Fail for a review of that
  commit that did not pass (conductor#470). `Conductor.Core.CodeReview` holds the closed checklist, the citation
  check, the shrinking blocking set and the budget of 2 fix tries.

  A merged pull request passes too: the Owner merged it, as for `Reversible`, so the Card reaches Done.

  A failed review with fix tries left stops the Card at `ReviewNotFailed` first, in Build. So a review that fails here
  spent the budget (`stop`): no Command fixes it, Conductor does not merge, and the Card waits in Review for the Owner,
  with a Stop of the cause `owner-decision`.
  """

  @behaviour Conductor.Core.Lifecycle.CheckTemplate

  # The newest code review, and the newest commit and the merge of the pull request.
  @impl true
  def facts, do: [:code_review, :pull_request]

  @impl true
  def check(%{pull_request: %{merged: true}}), do: :pass

  def check(%{code_review: %{commit: head, verdict: "pass"}, pull_request: %{head: head}}),
    do: :pass

  def check(%{code_review: %{commit: head}, pull_request: %{head: head}}), do: :fail
  def check(_facts), do: :wait

  @impl true
  def fix, do: :review_code

  # It waits on the code review, which its fix Command runs.
  @impl true
  def outside_work?, do: true
end
