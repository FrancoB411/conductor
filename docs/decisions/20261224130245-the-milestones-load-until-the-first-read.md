# The Milestones Load Until the First Read

**Date:** Thu 2026-12-24

**Status:** accepted. The TechLead decided it in
[card 745: The Progress page says "Loading" until Conductor read the milestones, instead of "No open milestone." after each Deploy](https://git.dendral.net/dendral/conductor/issues/745).

## Context

After a start, the StateKeeper holds no milestones until the GitHost Sensor's first good read of Gitea. It answered an
empty roadmap in that time. So the Progress page said "No open milestone." after each Deploy, and longer when Gitea did
not answer.

## Decision

1. **The roadmap that the StateKeeper answers says whether a read came: `read?`.** While it is false, the Milestones
   panel and the Shipped panel show the skeleton that they already have, marked "Loading".
2. **With no roadmap in the config, `read?` is true.** No Sensor reads milestones then, so the panels never wait for a
   read that does not come.
3. **Only the first `DependenciesChanged` Event since the start goes to the Displays.** The Engineer of card 745 decided
   this. Before, the Event went to the CommandPicker only, so an open page did not hear of the first read.

Rejected:
- Each `DependenciesChanged` Event goes to the Displays. The page would then load more often than today.
- The page waits for the first read before it shows anything. The lanes and the to-do lists are ready earlier.
- A table keeps the milestones over a restart. It is a second home for a Fact of Gitea.
- New words for the panel. The skeleton says it already.

## Consequences

- While each read fails, the panels keep "Loading". That is true: nobody knows the milestones. The Owner's to-do list
  names the Sensor that does not answer.
