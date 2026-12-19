# A Starting Engineer Has No Stop, and a Start Budget Bounds It

**Status:** superseded in part: [Each wait runs from a saved time](20261219174516-each-wait-runs-from-a-saved-time.md)
replaces point 1. The TechLead asked for it in
[card 472: A Card whose Engineer is starting shows as starting, not stopped, so a stopped Card always needs someone](https://git.dendral.net/dendral/conductor/issues/472).

## Context

Between the move of a Card out of the Build queue and the first hook of its Engineer's session, the view of the Card
had no Engineer. No Rule of `Conductor.Core.Stops` matched, so the Card got `no-reason`. On 2026-12-15 the TechLead's
to-do list held four false "stopped" items in one afternoon, and two needless Engineer restarts followed.

## Decision

1. **A Card in Build whose Engineer starts has no Stop within the start budget.** The Engineer starts from the time
   the Build queue names the Card's start (`BuildQueue.starting`: a start that ObanUniqueJob keeps and that no
   `Engineers` Fact saw yet), or the time an `Engineers` Fact names a session that sent no hook. The StopRecorder keeps
   that time in memory, as it keeps the time of a check with no status.
2. **The start budget is 5 minutes** (`config :conductor, Conductor.Core.Stops, start_budget: 300`). An Engineer
   clones, starts the AI Coding Tool and gets its first prompt in about a minute, so 5 minutes holds a slow start and
   still catches a dead one long before the 10 minutes of `no-reason`.
3. **Past the start budget the Card gets the new Cause `engineer-not-started`,** from the end of the budget, with a
   Time budget of 10 minutes. The TechLead acts: it restarts the Engineer.

Rejected: read the start time from the Oban job of `start_engineer`. Each Clock Fact would read the jobs table, and a
start that ran long ago would still give a time. Rejected: reuse `engineer-waiting`. That Cause has no Time budget,
so an Engineer that never starts would never reach the Owner.

## Consequences

- A `no-reason` Stop now means a Card that waits on nothing known: Conductor has a bug.
- A restart of Conductor starts the start budget again for each Engineer that sent no hook yet.
- An Engineer that runs with no hooks at all gets `engineer-not-started` after 5 minutes, where it had no Stop before.
