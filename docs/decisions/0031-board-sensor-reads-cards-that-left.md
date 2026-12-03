# 0031: The Board Sensor Reads the Column of Each Card That Left Build and Review

**Date:** Thu 2026-12-03

**Status:** accepted for conductor#98.

## Context

The Owner's move into Build approves the Card as it stands, and the Owner stops a Card with a move back to Draft
([0024](0024-two-owner-approvals.md)). `Approval.approve/1` drops the approved copy on a `Column` Fact of Draft. But the
Board Sensor read only the Build and Review columns, so it never sent that Fact. A Card that came back kept its first
copy, and Conductor wrote "changed after the move" against an old copy. app-template#28 went Build, Draft, Build, and
Conductor saw no change at all (conductor#103).

conductor#49 forbids a sweep: the Board Sensor reports no Card that it never saw in Build or Review.

## Decision

1. **The StateKeeper names the Cards it last saw in Build or Review** (`StateKeeper.cards_in/1`).
2. **The Board Sensor reads the column of each of them that left.** After it reads Build and Review, it asks the
   GitHost Adapter for the column of each such Card that it did not find there, and sends that `Column` Fact. A Card
   in Draft then loses its approval, and a Card in Done gets the Fact of Done.
3. **A Card in no column of the Board gets no Fact.** The Board Sensor skips it.

Rejected:

- **Read the whole Draft column each tick.** It reads every Draft Card each tick, though a Card leaves Build or Review
  rarely, and it comes close to the sweep that conductor#49 forbids.
- **The Board Sensor keeps its own list of the Cards it saw.** The StateKeeper already holds each Card's last column,
  and saves it across a restart ([0011](0011-facts-in-sqlite.md)). A second list could disagree with it.

## Consequences

- The Owner's next move into Build approves the Card as it then stands. The "Until conductor#98" line of 0024 ends.
- A Card that leaves costs one column read: the next tick finds it in its new column, so no further read comes.
- A Card that the Owner takes off the Board while it is in Build or Review costs one read of the Board each tick. The
  `# shortcut:` in `lib/conductor/inputs/sensors/board.ex` names this ceiling.
