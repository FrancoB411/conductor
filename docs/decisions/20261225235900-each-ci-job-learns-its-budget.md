# Each CI Job Learns Its Budget

**Date:** Fri 2026-12-25

**Status:** accepted. The TechLead picked the read of the Gitea API and the warning level of a learned budget in
[card 670: Conductor catalogs every CI job with its run time and queue wait, and warns the TechLead when a job or the runner's queue nears its budget, instead of a CI that slows or hangs unseen](https://git.dendral.net/dendral/conductor/issues/670).

## Context

In December 2026 the job `laws` grew from 3.5 to 14 minutes in three days, and the runner once ran nothing for 8 hours
while jobs waited. Nobody got a warning.
[Conductor judges capacity by its own budgets](20261225194744-conductor-judges-capacity-by-its-own-budgets.md) already
gave a rule for the machines.

## Decision

1. **CI uses the rule of the machines.** The CI Sensor reads the jobs every 10 minutes. `Conductor.Core.CiCatalog` turns
   them into capacity signals, and `Conductor.Core.Capacity` judges them.
2. **A job with no fixed budget learns one:** 1.25 times the 90th percentile of its run time of the last 7 days.
3. **A learned budget warns from 90% and ends under 85%.** A job that does not change is always at 80% of it. With the
   level of the machines, 80%, each healthy job would give a warning all the time.
4. **The runs live in memory only.** After a restart the Sensor reads them again, 40 runs at each read.
5. **An entry of the catalog names its repo.** Two repos can have a job of the same name with other run times.

Rejected alternatives:

- **A webhook of Gitea for each job.** Gitea has the event `workflow_job`. But Gitea cannot reach Conductor before
  [Dendral-Platform#742](https://git.dendral.net/dendral/Dendral-Platform/issues/742), and a runner that stops sends no
  event.
- **A learned budget of 1.5 times the 90th percentile, with the warning at 80%.** It finds a slower job later.

## Consequences

- `PR QA / e2e-2` has a learned budget for now: its 90th percentile was 13 min 53 s, past the 8 minutes that it should
  have.
  [Card 771: CI splits the browser tests by the time of every test file, instead of giving each new file to the slow job e2e-2](https://git.dendral.net/dendral/conductor/issues/771)
  makes it faster and gives it the fixed budget.
- A job that slows down over many days moves its learned budget too. Only a fixed budget stops that.
- In the first hours after a restart, a learned budget comes from fewer than 7 days.
