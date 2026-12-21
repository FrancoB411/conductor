# A Card That No Sensor Read Since the Start Is Unknown

**Status:** accepted. The TechLead filed
[card 649: Conductor decides nothing from a Fact that no Sensor read since the Card's newest start, write or read](https://git.dendral.net/dendral/conductor/issues/649)
from the audit of the bugs of 2026-12-21. This record extends
[A Fact read before the newest write is unknown](20261219180806-a-fact-read-before-the-newest-write-is-unknown.md)
from the newest write to the start of Conductor. The rest of that record stays.

## Context

The StateKeeper starts empty, and each Sensor reads on its own Poller. Until a Sensor read a Card, each decision maker
read the missing Fact as a real value. At each Deploy, an unread column was "no column": the Authenticator ended the
Engineer's token, and `Work.over/2` gave `:off_board`. Unread blockers were "no blockers": the `blocked` Stop of
Dendral-Platform#832 ended and started again at 7 Deploys. The late timer timed a wait from a done Command of 8 hours
before, and an old failed job stayed current through a restart of the Engineer and a push.

## Decision

1. **A Card that no Sensor read in full since the start of Conductor is unknown.** The Board Sensor sends the column
   last, so a Card with no `Column` Fact is unknown (`:not_open`). Each decision maker reads that one rule:
   - The Stops keep the open Stop and start none.
   - The Authenticator answers "retry" (503 with `retry-after`) to the Card's Engineer, not "ended".
   - `Work.over/2` ends no work. A Card that goes from `:not_open` to Done or closed ends its work, as a Card that goes
     from open work does.
2. **A wait on Conductor starts at the Clock Fact that first shows it**, or later: the end of the Card's newest Stop,
   or the Clock Fact at which the Card leaves an open Stop of another Cause than `conductor-error`. It never starts at
   an older done Command alone. The end of the Engineer's start budget moves later by the time that the API refused its
   hooks: from the later of the start of Conductor and the start job, to the Card's first full read. So a restart
   keeps the end of the budget when the Sensors read the Card at once (conductor#533).
3. **Newer work supersedes a failed Command:** a newer `start_engineer` or `restart_engineer` of the Card, or a push
   after the second of the last try.

Rejected:
- B. Hold all decisions until each Sensor ends one full read after a start. It covers the Deploy only, not a cleared
  blocker, a CI re-run or a stale failed job. One slow Sensor stops every Card.
- C. One patch for each symptom. The Owner asked for no accretive patches.
- D. The standby reads the Board before the hand-over. It helps on a Deploy only, not after a crash, and it keeps state
  outside its source.

## Consequences

- After a start, an Engineer's call waits up to one Board read. Its MCP client retries after the 503.
- The first full read of a Done or closed Card after a start ends its work, so the CommandPicker can queue its Stop
  Command again. ObanUniqueJob drops the Command when it ran already.
- A new Stop of a Card starts at most one Board read later after a start.
