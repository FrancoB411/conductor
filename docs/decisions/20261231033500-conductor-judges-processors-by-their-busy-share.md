# Conductor Judges Processors by Their Busy Share

**Date:** Wed 2026-12-30

**Status:** accepted. The Owner said yes to
[card 801: Conductor warns when a machine's processors are busy for 30 minutes, instead of when the Linux load number jumps](https://git.dendral.net/dendral/conductor/issues/801).
The Engineer chose point 3. This record replaces point 4 of
[Conductor judges capacity by its own budgets](20261225194744-conductor-judges-capacity-by-its-own-budgets.md) and point 2 of
[The capacity charts judge by the capacity budgets](20261226011537-the-capacity-charts-judge-by-the-capacity-budgets.md).

## Context

On 2026-12-30 the TechLead's to-do list warned of the load of `dendral-server` while its processors were about 40% busy.
Linux samples the load every 5.001 seconds. A program that wakes every 5 seconds falls into step with the sample about
every 6.95 hours, and then the load jumps with no more work.

## Decision

1. **The signal of the processors is their busy share, as the average of 30 minutes.** Its budget is 90%, and the load is
   no signal any more.
2. **A warning starts at the budget itself, and ends under 90% of it.** The CI work of Workstation-1 often takes the
   average past 72%, the default warning level.
3. **The trend of the processors gives no warning.** The busy share goes up and down with the work, so a line through 24
   hours would warn while the processors have room.

Rejected alternatives:

- **The CPU pressure of Linux.** It measures waiting work best, but the store has no such data for `dendral-server`.
- **A higher limit for the load.** The jump stays, and a real problem shows later.

## Consequences

- The CPU chart takes its colors from the same level, so it turns amber at 90%, not at 72%.
- No signal shows a machine that is stuck on its disk. The wait for a disk counts as busy, so such a machine warns only
  when almost every CPU thread waits for 30 minutes.
