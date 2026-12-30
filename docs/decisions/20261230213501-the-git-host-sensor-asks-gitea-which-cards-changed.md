# The GitHost Sensor Asks Gitea Which Cards Changed

**Date:** Wed 2026-12-30

**Status:** accepted. The Owner approved the choice with
[card 797: Conductor asks Gitea which Cards changed and reads only those, instead of reading every Card again every 10 seconds](https://git.dendral.net/dendral/conductor/issues/797).

## Context

Every 10 seconds, the GitHost Sensor read the dependencies of each Card of each open milestone. On Wed 2026-12-30 that
was about 930 requests a minute, more than half of all requests to Gitea. Nearly all answers were the same as before,
and each new Card added one more request to each pass.

## Decision

1. **The Sensor asks one question at each pass: which Cards changed since the newest `updated_at` that Gitea gave?** It
   reads the dependencies of those Cards only. The Engineer checked the live Gitea 28.3.0 first. A link and its removal
   change the `updated_at` of both Cards. A new title, state or milestone changes it too. The search includes the second
   of `since`.
2. **The full read uses the same search, with no `since`.** It runs at each start and once an hour. So one function
   builds the graph from both reads.
3. **The Sensor takes the time from the `Date` header of Gitea, never from the workstation.** `updated_at` has whole
   seconds. When a Card changed in the second of the search, a later link can keep the same `updated_at`. So the next
   pass reads that Card once more.
4. **The StateKeeper keeps a milestone of a Card by its repo and its id.** Gitea gives a new title to a milestone and
   does not change its Cards.

Rejected alternatives:

- **Webhooks of Gitea to Conductor.** The server then needs a connection to the workstation, and Conductor loses each
  webhook while the workstation is off. Gitea has no webhook for a link or for a move between columns.
- **The same loop once a minute.** Conductor still reads each Card again, and the drawings are older.

## Consequences

- A pass in which no Card changed sends 3 requests. The cost of a pass grows with the changed Cards only.
- A comment on a Card is a change too, so Conductor reads the dependencies of that Card again.
- A deleted Card, a new title of a milestone, the close of a milestone and a change of a blocker of another
  organization can show up to one hour later. Each edit of a milestone shows sooner when any Card changes.
