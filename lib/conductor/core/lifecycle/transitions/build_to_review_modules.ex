defmodule Conductor.Core.Lifecycle.Transitions.BuildToReview do
  @moduledoc """
  Moves a Card from Build to Review (guides/architecture/card-lifecycle.md, section 3).

  Its only job is to hold the list of its Checks, so its file name ends in `_modules.ex`, and Credo's limit of module
  dependencies leaves it out (docs/decisions/20261205042011-list-modules-by-one-pattern.md): the table holds 15 Checks
  since conductor#696.
  """

  @behaviour Conductor.Core.Lifecycle.Transition

  alias Conductor.Core.Lifecycle.Checks.CIEnded
  alias Conductor.Core.Lifecycle.Checks.CIGreen
  alias Conductor.Core.Lifecycle.Checks.CodeReviewPassed
  alias Conductor.Core.Lifecycle.Checks.CommentAnswered
  alias Conductor.Core.Lifecycle.Checks.CommitMatches
  alias Conductor.Core.Lifecycle.Checks.EpicTestMatchesFeature
  alias Conductor.Core.Lifecycle.Checks.MasterCurrent
  alias Conductor.Core.Lifecycle.Checks.NoBlockers
  alias Conductor.Core.Lifecycle.Checks.NoConflicts
  alias Conductor.Core.Lifecycle.Checks.NoShortcuts
  alias Conductor.Core.Lifecycle.Checks.NotDraft
  alias Conductor.Core.Lifecycle.Checks.PullRequestOpen
  alias Conductor.Core.Lifecycle.Checks.RequiredChecksReported
  alias Conductor.Core.Lifecycle.Checks.Reversible
  alias Conductor.Core.Lifecycle.Checks.ReviewNotFailed

  @impl true
  def from, do: :build

  # The order of the table of card-lifecycle.md (conductor#122). A Card goes to Review only when CI passed on the newest
  # commit of its pull request (conductor#20). While CI runs, the walk stops at CIEnded, which has no fix, so Conductor
  # waits; a red CI stops it at CIGreen (conductor#66). A failed code review of the newest commit keeps the Card in
  # Build (conductor#165). A Card of an Epic waits in Build until its Epic test holds the Epic's newest Feature
  # (conductor#201). The code review runs right after the first green CI (conductor#630): NoShortcuts and
  # CodeReviewPassed come after CIGreen, so the review sees only green code, and before MasterCurrent, so a failed
  # review costs no merge-queue turn and no second CI run. NoShortcuts comes before the code review, so no review runs
  # while a tag that the Card fixes stays (conductor#198). A green, reviewed branch behind master stops the walk at
  # MasterCurrent, whose fix updates the branch in its turn of the merge queue, so CI runs on the newest master
  # (conductor#49, conductor#548); a passed review carries over that update (conductor#590). MasterCurrent comes after
  # CIGreen: a red CI goes to the Engineer first, and an Engineer at work gets no update between its pushes.
  # Reversible comes right before MasterCurrent (conductor#652): an Irreversible Card waits on the Owner's grant
  # "merge <repo>#<n>" with no turn of the merge queue, so no update and no CI run is spent while it waits. After the
  # grant it gets one update in its turn, as a reversible Card does.
  # CommentAnswered comes right before Reversible (conductor#696): a Card whose Engineer has not answered a Comment of a
  # person waits with no turn of the merge queue, and Conductor never merges ahead of the Comment.
  @impl true
  def checks,
    do: [
      NoBlockers,
      PullRequestOpen,
      NotDraft,
      CommitMatches,
      NoConflicts,
      ReviewNotFailed,
      EpicTestMatchesFeature,
      RequiredChecksReported,
      CIEnded,
      CIGreen,
      NoShortcuts,
      CodeReviewPassed,
      CommentAnswered,
      Reversible,
      MasterCurrent
    ]
end
