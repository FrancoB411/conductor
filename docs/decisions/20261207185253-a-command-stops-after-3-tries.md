# A Command That Fails Gets 3 Tries in 30 Minutes, Then Stops With a Delay

**Status:** accepted. The Owner approved the limit on Mon 2026-12-07: "ok 30 min max for all three. Write the cards."
[Card 309: A Command that fails 3 times stops, and the Owner gets a Delay instead of hours of retries](https://git.dendral.net/dendral/conductor/issues/309)
holds the design. This record changes item 3 of
[Commands try to pass their Checks](20261205235729-commands-try-to-pass-their-checks.md): a failure that a later try
can pass gets 3 tries, not 20.

## Context

On the night of Sun 2026-12-06, 4 merges failed on a wrong merge token. `ObanUniqueJob` set no `max_attempts` and no
`backoff/1`, so Oban's default held: 20 tries over about 3 weeks. The backoff spaced the tries out to hours, so the
Cards waited all night, and the Owner learned of it in the morning.

## Decision

1. **Each job of `ObanUniqueJob` has 3 tries.** The 2nd comes 5 minutes after the 1st, and the 3rd 25 minutes after the
   2nd. So all 3 end within 30 minutes of the first, past a Gitea restart such as the nightly backup (2:00 to about
   2:25 AM EST). After the 3rd failed try Oban discards the job.
2. **A discarded job keeps its `conductor-error` Stop.** The StateKeeper reads a discarded job as a failed Command that
   Oban runs no more, until a newer job of the same Card and Command completes. At the end of the Stop's Time budget
   of 30 minutes the Stop is a Delay, by the path of the other Delays.
3. **A new input gives 3 new tries.** A discarded job holds no unique key (Oban's default unique states leave out
   `discarded`), so a new fingerprint that picks the Command again inserts a new job. The Owner can also retry the job
   with `Oban.retry_job/1`.

The alternatives:

- **Oban's default, 20 tries.** It is the cause of the night of Sun 2026-12-06.
- **A Delay at once for a stopped Command, with no Time budget.** It needs a new path past the Stops. The Card leaves
  it out of scope, for a new Card if the Owner wants it.
- **Cancel the job after 3 tries in each Command.** Each Command would count its own tries. One worker option counts
  them for all.

## Consequences

- A Command that keeps failing stops within 30 minutes, and its Delay comes about 30 minutes after its Stop opens.
- A merge whose pull request is merged and a merge race would give a false Delay after 3 tries. Card 307 and card 308
  fixed both before this record.
- The Remover deletes a discarded job when its Card steps into Done, and Oban's Pruner after 30 days, as before. The
  bound of the jobs table does not change.
- A Delay reaches no one outside the Board while `ACTIVEPIECES_ALERT_URL` is not set: only the `Delay` label and the
  comment show it.
