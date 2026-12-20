# Conductor Reads Its State From Gitea and the Job Queue, Not From a Saved Copy or Memory

**Date:** Fri 2026-12-18

**Status:** accepted. The Owner decided the order of sources in the restart plan of
[card 545: Conductor reads each Card from Gitea, and each done Command and each request to run a Check again from the job queue, after a restart, instead of from a saved copy and from memory](https://git.dendral.net/dendral/conductor/issues/545).
It replaces [0011](0011-facts-in-sqlite.md), and item 3 of
[A request to run a Check again is a Fact of the Card](20261205192255-run-a-check-again-is-a-fact.md).

## Context

[0011](0011-facts-in-sqlite.md) saved the Facts of each open Card in the `card_states` table, so a restart published no
Event and ran no Command a second time. Since then ObanUniqueJob keeps each job with the key of its Card, Command and
fingerprint for good, so the job queue drops a repeated Command by itself.

Each other copy was a second source that could disagree with its first:

- The saved Facts of a Card could disagree with the Card on Gitea.
- The StopRecorder kept the merge, the ask to end a session and the newest Command of each Card in memory only. A
  restart lost them, so the Stops timed each wait from Conductor's start (`known_from`), and a restart started each
  wait again.
- The StateKeeper kept each request to run a Check again in memory only. The fix job of the request already held its
  time.
- Two readers read a done result: `CommandResults.of/1` missed `restart_engineer`, and the StopView read any result
  that starts with "done" as done.
- Oban's Lifeline put back a job of an old copy after 30 minutes. On 2026-12-18 a `review_code` job waited 30 minutes
  after a restart, though the longest Command, the code review, stops after 10.

## Decision

1. **The order of sources.** Conductor keeps each fact in one source, in this order: the Card on Gitea, then the job
   queue in SQLite, then memory only for what neither can hold.
2. **The StateKeeper starts empty.** It reads and writes no `card_states` row. The Sensors read each Card from Gitea
   after a start. The table stays, unread, for a RollBack, until
   [card 546](https://git.dendral.net/dendral/conductor/issues/546) drops it.
3. **The Stops read each done Command from the job queue.** ObanUniqueJob keeps the result text and the time of the
   last Clock Fact of each run in its job's `meta`: Oban completes a job both for `done` and for `done: <what>`, and
   stamps its own times with the system clock. `CommandResults.done?/1` is the one reader of a done result.
4. **No floor of Conductor's start.** The Stops time each wait from Gitea, the job queue and the hooks, so a restart
   gives the same Stops.
5. **A request to run a Check again lives in its fix job.** The fix job names the Check and the time of the request.
   When a Fact names a Card that the StateKeeper does not hold, it puts the request of each Check of the Card's stored
   jobs first.
6. **Lifeline puts back an orphaned job after 12 minutes**: the review limit of 10 minutes, plus 2.

## Alternatives

- **Keep the saved copy, and save the Command results too.** Rejected: each saved copy is a second source of a fact
  that Gitea or the job queue already holds.
- **A marker comment on the Card for each request to run a Check again.** Rejected: it adds one marker kind and one
  Command, and the fix job holds the request already.
- **Keep the request in memory.** Rejected by item 1: the job queue can hold it.
- **Treat each completed job as done.** Rejected: a merge that only updated a branch behind master completes too, and
  is no merge.

## Consequences

- After a start, the first walk of each Card publishes its `CardChanged`. ObanUniqueJob drops each Command that ran.
- A Card in Draft loses its `blocked` and `spec-invalid` Stops after a start, until a later Card reads the Cards in
  Draft.
- A Card with no known state start and no done Command in the job queue has no time to wait from, so it gets no
  `conductor-error` Stop from the fallback of Rule 18 of `Conductor.Core.Stops`.
- The daily delete of the Action log waits for the first `BuildOrder` Fact after a start.
