# The Progress Page Names Each Repo That Holds a Finished Milestone Open

**Date:** Wed 2026-12-23

**Status:** accepted. The TechLead picked this option in
[card 715: The Progress page names the repo where a finished milestone is still open, instead of showing the milestone as active with no reason](https://git.dendral.net/dendral/conductor/issues/715).
The Owner approved the Card with the move into Build.

## Context

A milestone of several repos is one Gitea milestone in each repo, with the same title. Conductor joins them by title.
The title is open while one of them is open. When the last Card merges, Conductor closes only the milestone of that
Card's repo. On 2026-12-22 the source-of-truth milestone had no open Card, but
[its milestone in guides](https://git.dendral.net/dendral/guides/milestone/21) was still open. The Milestones panel
showed it as active work and gave no reason.

## Decision

The row of a finished milestone names each repo whose milestone is still open, and links to it. A milestone is finished
when it has at least one Card and each of its Cards is closed. The Owner closes the milestone in Gitea. Conductor
writes nothing new.

## Alternatives

- **Conductor closes each milestone that has no open Card.** Rejected: it is a new write during the feature freeze. It
  would also close a new milestone that has no Card yet.
- **The page shows a title as Shipped when each of its Cards is closed.** Rejected: the page would hide a milestone
  that is still open in Gitea.

## Consequences

- The Owner sees why the milestone is still in the panel, and finds it with no search over the repos.
- The Sensor makes no new read of Gitea: it already lists the open milestones of each repo.
- The Owner still closes each such milestone by hand.
