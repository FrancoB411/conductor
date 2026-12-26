# The Capacity Charts Judge by the Capacity Budgets

**Date:** Fri 2026-12-25

**Status:** accepted. The Owner chose the six charts and approved their mockup on Wed 2026-12-23 in
[card 732: The Progress page shows how full the CI places, the CPU, the memory and the disk are, and how long a job waits, instead of a slow CI that the Owner notices by eye](https://git.dendral.net/dendral/conductor/issues/732).
The Engineer chose points 1 to 5.

## Context

On 2026-12-23 CI was slow, and no chart said why. The TechLead gave three different answers in one hour. The capacity
signals of [Conductor judges capacity by its own budgets](20261225194744-conductor-judges-capacity-by-its-own-budgets.md)
already had one list of budgets.

## Decision

1. **A chart takes its color from the capacity rule.** It is amber from the warning level on, and red past the budget.
   So a chart turns amber or red at the value that puts a new signal on a to-do list.
2. **The CPU has a budget of 90% that only its chart reads.** The list had no budget for the busy share of the CPU, only
   for the load. A full CPU is normal while CI runs, so it sends no message.
3. **An hour of a chart is the 60 minutes up to the read.** An hour of the clock would hold only a few minutes right after
   it starts, so its average would jump.
4. **The page reads the store at each load, and no more than half a second.** The StateKeeper keeps only the hours of
   CI, as no store holds them.
5. **An hour of CI that starts before the oldest run that Conductor read has no value.** After a restart Conductor reads
   the runs again step by step, and an empty hour would look like a free runner.

Rejected alternatives:

- **The far lines of the other measures**, such as twice the goal. They would add a second number beside each budget.
- **The Capacity Sensor keeps the samples for the page.** They would be up to 10 minutes old, and the store holds them
  already.

## Consequences

- The number of CI places stands in Conductor's config too. Whoever changes the CI runner changes it there.
- In the first minutes after a restart, the charts of CI may show "not measured".
- An hour in which no CI job started has no wait, so the chart then says "not measured".
