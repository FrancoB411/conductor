defmodule Conductor.Features.Conductor49Test do
  # Pending stubs of card 49: a Command whose check fails tries to pass it; Conductor stops a Card only for a decision
  # a person must make. Part 2 (folded from card 197) runs MasterCurrent in Build. The Card turns each stub into a
  # Cabbage test first, then builds until it passes (conductor#138).
  use Conductor.PendingFeature, file: "conductor-49.feature"

  # Card: http://127.0.0.1:3000/dendral/conductor/issues/49
  # Design: guides/architecture/card-lifecycle.md#4-fixes (line 220): a fix is a wait, a Command or an act by a role;
  # the Card adds the rule as one decision record and one sentence there.
  # Build: lib/conductor/adapters/git_host.ex and git_host/gitea.ex get update_branch/1 (Gitea's POST
  # /repos/{owner}/{repo}/pulls/{index}/update) and the twin answers it; lib/conductor/commands/merge_pull_request.ex
  # updates the branch on "behind master" and gives no error; lib/conductor/runtime/oban_unique_job.ex cancels the job
  # of a stopped Command, so Oban runs it no 20 times.
  # Prove: given a Card whose pull request is behind master (the test GitHost refuses the merge for that reason), when
  # ObanUniqueJob runs MergePullRequest, then the Adapter updated the branch and the Command gave no error. Contract
  # test: the recorded Gitea refusal tells "behind master" from the other refusals.
  # Capacity: none. Laws: none.
  @tag card: 49
  pending "A failed check with a known fix applies the fix and the Command goes on"

  # Card: http://127.0.0.1:3000/dendral/conductor/issues/49
  # Design: guides/architecture/card-lifecycle.md#5-append-only-marker-comments-and-board-sync (line 284), "Board
  # sync": the Conductor acts only on the Cards of its Board; guides/architecture/card-lifecycle.md#the-owners-two-approvals
  # (line 139): the move into Build approves the Card.
  # Build: each Command that needs the Card on the Board (MergePullRequest, MoveCard) puts the one Card of the running
  # Command in Draft with GitHost.add/2 and writes one comment; it never sweeps for Cards with no column.
  # Prove: given a Card in no column of the Board (the test GitHost) and a second such Card with no running Command,
  # when a Command that needs the Board runs for the first, then the first is in Draft with exactly one comment and
  # the second stays on no column.
  # Capacity: none. Laws: the CommandPicker laws of test/laws (card 64), if the pick changes.
  @tag card: 49
  pending "A Command that needs the Card on the Board puts it in Draft for the Owner's approval"

  # Card: http://127.0.0.1:3000/dendral/conductor/issues/49
  # Design: guides/architecture/card-lifecycle.md#4-fixes (line 227), "An act by a role": the fix goes to the party the
  # design gives it to; the Owner's words on the Card: a merge conflict goes to the Engineer.
  # Build: on a refusal that the Engineer can fix, MergePullRequest types the GitHost's reason into the Engineer's
  # session through the Engineer Adapter (TellEngineer), fingerprinted by the newest commit; the Card stays in Review.
  # Prove: given a Card whose branch the test GitHost cannot update from master, when MergePullRequest gets the
  # refusal, then the test Engineer gets one line with the reason, the Card stays in Review, and a second run for the
  # same newest commit types no second line.
  # Capacity: none. Laws: none.
  @tag card: 49
  pending "A merge conflict goes to the Engineer"

  # Card: http://127.0.0.1:3000/dendral/conductor/issues/49
  # Design: the MasterCurrent row of guides/architecture/card-lifecycle.md#reviewtodone (line 196); the Card moves the
  # row to guides/architecture/card-lifecycle.md#buildtoreview after NoConflicts.
  # Build: lib/conductor/core/lifecycle/checks/master_current.ex in transitions/build_to_review.ex after NoConflicts, a
  # Fact for "behind master" in lib/conductor/inputs/sensors/git_host.ex (Gitea's compare or the pull request's
  # merge_base), and lib/conductor/commands/update_branch.ex with its name in core/command_names.ex and its pick in
  # core/command_picker.ex; the Adapter call update_branch/1 is the one of the first scenario.
  # Prove: given a Card in Build whose pull request is behind master with no conflict, when the Walk runs
  # BuildToReview, then MasterCurrent gives Fail with the update as its fix, fingerprinted by the master commit, the
  # branch is updated once for that commit, and CI runs on the new commit.
  # Capacity: none. Laws: the CommandPicker laws of test/laws (card 64) cover the new pick.
  @tag card: 49
  pending "Conductor updates a branch behind master in Build"

  # Card: http://127.0.0.1:3000/dendral/conductor/issues/49
  # Design: guides/architecture/card-lifecycle.md#buildtoreview (line 172): a Check of BuildToReview that fails keeps
  # the Card in Build; the conflict goes to the Engineer, as in Review.
  # Build: UpdateBranch, on a refusal, tells the Engineer once for the newest commit, as MergePullRequest does.
  # Prove: given a Card in Build whose branch the test GitHost cannot update from master, when the update is refused,
  # then the test Engineer gets one line that names the conflict and the Card stays in Build.
  # Capacity: none. Laws: none.
  @tag card: 49
  pending "A conflict in Build goes to the Engineer"
end
