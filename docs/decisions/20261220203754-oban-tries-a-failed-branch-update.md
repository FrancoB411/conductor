# Oban Tries a Failed Branch Update Again, Not the Gitea Adapter

**Status:** accepted. The TechLead picked the design in
[card 588: Oban tries a failed branch update again, instead of a sleep loop in the Gitea Adapter](https://git.dendral.net/dendral/conductor/issues/588).
It keeps the bound of [3 tries, then a Delay](20261207185253-a-command-stops-after-3-tries.md).

## Context

Gitea answers an empty 500 to a branch update in a short fault. Conductor#429 added a loop to the Gitea Adapter: the
Adapter slept and sent the update again, up to 3 times. ObanUniqueJob also tries each Command 3 times. So two layers
retried one failed update, and the Adapter blocked its job with a sleep. The guide
[loop-and-state.md](../../guides/architecture/loop-and-state.md) gives each wait inside an action one shared
function, `Conductor.Runtime.Poller.wait_until/2`. The sleep was a second one.

## Decision

1. **The Adapter sends the update once.** When Gitea refuses it, the Adapter reads the pull request again, as
   conductor#495 added. When the branch holds the newest master, the update is done. Otherwise the Adapter gives the
   5xx as an error.
2. **ObanUniqueJob tries the UpdateBranch Command again.** Its backoff sends the second try 5 minutes later, as for
   every other Command. The setting `update_retry_ms` goes.

## Alternatives

- **The UpdateBranch Command returns `{:snooze, 3}` on a 5xx.** Rejected: a snooze spends no try, so a long fault
  loops with no bound.
- **Replace the sleep with `Poller.wait_until/2`.** Rejected: it keeps a second retry layer. A retry in two layers
  multiplies the calls in a fault ([Google SRE book](https://sre.google/sre-book/addressing-cascading-failures/)).

## Consequences

- One layer retries each failed Command, with one bound: 3 tries in 30 minutes.
- No Command sleeps inside its job.
- A short Gitea fault now holds the update for 5 minutes, not 3 seconds. The Card shows a `conductor-error` Wait until
  the next try.
