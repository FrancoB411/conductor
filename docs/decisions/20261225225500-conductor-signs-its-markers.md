# Conductor Signs Its Markers

**Date:** Fri 2026-12-25

**Status:** accepted. The TechLead named the options and the pick in
[card 760: Conductor counts only the approval and review comments that it signed itself, instead of each such comment of the account that all sessions share](https://git.dendral.net/dendral/conductor/issues/760),
and the Owner moved the Card into Build.

## Context

Conductor keeps its approvals, its code reviews and its shortcut searches as marker comments on the Card, and reads
them back as Facts. It trusted each marker of its own Git host account. All sessions write with that account. So a
session could write a merge approval or a passed review, and Conductor believed it. No case is known.

## Decision

1. **Each marker comment that becomes a Fact ends with a signature.** The signature is a `Phoenix.Token` with the key of
   the other tokens. It covers the Card and the whole text of the comment, not only the marker: the Score row of a review
   is a Fact too.
2. **The signature stands on its own line after the marker.** The marker keeps its form, so the version before this one
   reads it after a RollBack.
3. **A second copy of a signed comment on the same Card counts for nothing.** A merge approval names the key of the
   approval that it belongs to, so the grant of an earlier move never counts again.
4. **An old comment with no signature counts by its time.** Conductor's account wrote it, and its last write is before
   `signed_from`, Mon 2026-12-28 00:00 UTC. That time lies after the Deploy, because the old version writes unsigned
   comments until then. An old merge approval never counts.
   [Card 769: Conductor counts no approval or review comment without its signature, instead of still counting the old ones](https://git.dendral.net/dendral/conductor/issues/769)
   deletes this rule.

## Alternatives

- **A Git host account of its own for Conductor.** Rejected as the only lock: the Owner must make it, and an account
  that may write to the repo may also edit the comments of others. It is still a good second step.
- **Keep the approvals in SQLite only.** Rejected: a restart reads them from the Card
  ([Gitea, then the job queue](20261220230244-state-from-gitea-and-the-job-queue.md)).
- **Drop each old comment.** Rejected: Conductor would review each open pull request again. The job queue would also
  drop the second approval comment of a Card, so the grant of its merge could never count.

## Consequences

- No session forges, copies or edits a marker that counts. The TechLead's to-do list names each comment that tries.
- An Irreversible Card with a merge approval from before this change needs the Owner's line once more.
- Until `signed_from`, a session can still write a marker with no signature that counts.
- A session can still delete a comment. A deleted review can bring an older review back.
- A new signing key ends every signature: Conductor then reviews each open pull request again.
