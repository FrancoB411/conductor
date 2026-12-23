# The Measures Sensor Reads the Merges in Parallel, and a Failed Read Runs Again Soon

**Date:** Wed 2026-12-23

## Context

On 2026-12-23 the Performance charts stayed empty for 10 minutes after a Deploy. The Measures Sensor read the merges of
7 days one after the other, so each merge made the read slower. The Poller stops a read at 60 seconds, and the next read
came 10 minutes later. No `SensorRead` Fact named the Measures Sensor, so nobody saw the failure.

## Decision

The TechLead chose option A of
[card 722: The Performance charts fill within a minute of each Deploy, and a failed read shows and runs again, instead of leaving the charts empty for ten minutes with no reason](https://git.dendral.net/dendral/conductor/issues/722):

- **A. Read in parallel, try again soon, and show the failure.** The Sensor reads at most 8 merges at the same time. A
  failed read runs again after 30 seconds. Two failed reads in a row name the Sensor on the Owner's to-do list.

One read of the merges also serves today, the day before and the week before. Three reads of the same merges would
pass 30 seconds on a Monday with 150 merges.

Rejected:

- **B. A longer time limit.** The charts fill later still, and each new merge makes the read slower.
- **C. Save the last read in the database.** It adds a second copy of what Gitea already holds.
- **D. Read only 24 hours at the start.** The merge budget needs the 7 days in the same Fact.

## Consequences

- The Measures Sensor sends up to 8 calls to Gitea at the same time.
- A failed read of the merges sends no Fact of any period. The next read, 30 seconds later, tries all of them again.
- While one period fails, the Sensor reads every period again each 30 seconds.
