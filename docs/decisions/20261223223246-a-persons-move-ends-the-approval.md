# A Person's Move After the Approval Ends It

**Date:** Wed 2026-12-23

**Status:** accepted. The TechLead named the options, and the Engineer picked one, in
[card 740: Conductor asks for a new approval of an Irreversible merge after each move back to Draft, instead of counting the old approval again after a restart](https://git.dendral.net/dendral/conductor/issues/740).
It extends
[The Owner Approves an Irreversible Merge by Grant](20261221064136-the-owner-approves-an-irreversible-merge-by-grant.md):
its promise "a move back to Draft withdraws it" now holds over a restart too.

## Context

Only the memory of the StateKeeper held the withdrawal of an approval. After a restart, the next move into Build found
the old approval comment on the Card, with the grant of its merge. So Conductor could merge an Irreversible Card with no
new grant. Each Deploy is a restart.

Gitea's timeline of a Card holds its comments and its moves in one order. A move names its account and its time. It
does not name its column.

## Decision

1. **A move by a person after the approval comment ends that approval, with its grant.** A person is each account but
   the one that wrote the approval comment, which is Conductor's own. Conductor moves a Card forward only, so each move
   back to Draft is a person's. The removal of a Card from the Board counts as a move.
2. **Conductor reads the moves from the timeline that it reads already** for the pull request of the Card. So a pass
   makes no new call, and Conductor writes no new comment.
3. **When Conductor cannot tell, it asks the Owner again.** A person's move from Build to Review ends the approval too.

## Alternatives

- **A marker comment of the withdrawal.** Rejected: Conductor cannot write it for a move that it did not see, such as
  a move to Draft and back while no copy of Conductor ran.
- **The newest move of any account ends the approval.** Rejected: Conductor's own move into Review would end each
  approval.
- **A table of the withdrawals in SQLite.** Rejected: Gitea is the one source of the state of a Card.

## Consequences

- A restart at any step gives the same answer. The law `DraftEndsTheApproval` tests it.
- At the Deploy of this change, a Card that a person moved after its approval gets one new approval comment. An
  Irreversible Card then waits for a new grant.
- When the Owner and Conductor share one Gitea account, the timeline cannot tell their moves apart. Then only the
  memory of the StateKeeper holds the withdrawal, and a restart loses it.
