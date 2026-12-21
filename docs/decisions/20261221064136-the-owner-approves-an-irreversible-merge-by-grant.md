# The Owner Approves an Irreversible Merge by Grant, and Conductor Merges It in Its Turn

**Date:** Mon 2026-12-21

**Status:** accepted. The Owner picked it on 2026-12-21 through the TechLead's question, in
[card 652: The Owner approves an Irreversible Card's merge with a grant line](https://git.dendral.net/dendral/conductor/issues/652):
"Approve by grant (Recommended)". It changes the second approval of [0024](0024-two-owner-approvals.md): the Owner
still approves the merge of an Irreversible Card, with a grant line in place of Gitea's merge button.

## Context

`Reversible` was Check 1 of `ReviewToDone`, and `MasterCurrent` was the last Check of `BuildToReview`. So an
Irreversible Card that waited on the Owner failed `MasterCurrent` each time master moved. The merge queue put the Card
first, updated its branch, ran CI, and gave up the turn at `Reversible`. On 2026-12-21, conductor#546 got 5 branch
updates, 4 "Moved back to Build" comments and 4 code reviews while it waited. Twice the Owner was told to merge and
found the Card gone from his list. Gitea blocks the merge of an outdated pull request, so only the update right before
the merge is needed.

## Decision

1. **The grant line `merge <repo>#<n>` approves the merge.** It is a grant kind of the existing grants of
   [card 325: The Owner grants a move into Build in the TechLead chat](https://git.dendral.net/dendral/conductor/issues/325). The
   TechLead spends it with the tool `approve_merge`, and the Authorizer refuses the tool with no live grant for the
   Card. The Command writes one marker comment on the Card. The GitHost Sensor reads it back into the approval of the
   move, so a restart reads the same grant, and a move back to Draft withdraws it.
2. **`Reversible` moves into `BuildToReview`, right before `MasterCurrent`.** It passes on the grant. An Irreversible
   Card with no grant stops the walk there, so it never enters the merge queue and gets no branch update. It waits in
   `Build`, with the Stop `owner-decision` on the Owner's to-do list.
3. **After the grant, the Card follows the path of a reversible Card:** its turn of the merge queue, one update, one
   CI run, and the merge by Conductor.

## Alternatives

- **No update while the Owner waits; the Owner asks for one update, then presses merge.** Rejected by the Owner: two
  touches for each Card.
- **Keep the Owner's merge button as it is.** Rejected by the Owner.
- **Move `MasterCurrent` into `ReviewToDone`, after `Reversible`.** Rejected: every green Card would wait for its turn
  in the `Review` column, so the merge queue would lose the Owner's Board order of the `Build` column.

## Consequences

- One branch update and one CI run for each Irreversible merge, after the grant, and none before it.
- An Irreversible Card that waits on the Owner shows in `Build`, not `Review`. The `Review` column holds only Cards
  that Conductor merges next.
- The Owner can still merge by hand in Gitea. Then `PullRequestMerged` passes, as before.
