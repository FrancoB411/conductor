# Shipped Only Warns After the Merge

## Context

On Thu 2026-12-17 the Engineer merged card 912 (Activepieces memory limits), and Conductor showed it in Done. After the
Owner's apply, Activepieces crashed 123 times, and the Owner found it by hand (card 922). A merge ended the walk
([A merge ends the Card](20261204203015-a-merge-ends-the-card.md)), so no Check read production. Each Definition of
Done already names its smoke lines (`Test: smoke`), but nothing ran them as a gate.

The Owner chose Option A of the TechLead's inventory, conductor#514: one new Check, and no new Stage, column,
Transition, Cause, table or Sensor. It is the Expand step of
[Expand and Contract for a New Check](https://git.dendral.net/dendral/guides/src/branch/master/changing-code.md#expand-and-contract-for-a-new-check).
The Owner also decided three points in the TechLead chat: `dendral infra apply` posts its smoke result as a commit
status on the master commit; no daily run, only the run at the merge and `run_check_again`; and no "Merged" state, the
Card shows "Deploying" until the smoke status arrives.

## Decision

The Engineer of conductor#514 built the Card's design:

- **The walk of a merged Card runs `Shipped`, and the Stage does not read it.** This amends "A merged pull request ends
  the walk after `DraftToBuild`" of [A merge ends the Card](20261204203015-a-merge-ends-the-card.md): after
  `DraftToBuild` passes, the walk of a merged Card still gives `done` with no fix, and also runs `Shipped`, the last
  Check of `ReviewToDone`, and keeps its result. So the work of the Card ends at the merge, and its Engineer with it.
- **A red `Shipped` keeps its `Fail`, and only warns.** Conductor posts `conductor/Shipped` as `failure` on the merge
  commit and writes one warning on the Card that names each red status. A Contract Card later makes a red `Shipped`
  keep the Card out of Done.
- **The Sensor reads the merge commit only for a Card with a smoke line.** The GitHost Sensor reads the statuses of the
  merge commit only for a merged Card whose `Success Criteria` name `Test: smoke`. `Shipped` passes any other Card at
  once.
- **`run_check_again` with `Shipped` reads the Card again first.** The Board Sensor reads no Card in Done, so this read
  is how a smoke status that comes after the merge reaches the Check. It also gives the Facts of a merged Card that a
  restart dropped.

Rejected: a Wait of `Shipped` that keeps the Card in Review until the smoke tests report (it keeps the Engineer
running after the merge, and the Owner chose "Deploying", not a new state); a Sensor that reads each Card in Done
again (the Owner chose no daily run); reading every merge commit (most Cards have no smoke line, and each read is one
more call to the Git host).

## Consequences

- A merged Card with a smoke line shows "Deploying" in the `card` query until its smoke status arrives and someone
  runs `Shipped` again, then "Shipped", or "Done" with a warning on the Card.
- A merged Card with no smoke line shows "Shipped" at once.
- Conductor keeps the result of `Shipped` in memory only, as it keeps every result: after a restart the `card` query
  shows none until the next `run_check_again` with `Shipped`.
