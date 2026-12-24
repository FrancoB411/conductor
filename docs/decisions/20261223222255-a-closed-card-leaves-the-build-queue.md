# A Closed Card Leaves the Build Queue

**Date:** Wed 2026-12-23

**Status:** accepted. The TechLead picked option A in
[card 741: Conductor starts no Engineer for a Card that someone closed in Build, instead of starting a new one each time it stops the last](https://git.dendral.net/dendral/conductor/issues/741).
It adds one condition to [Conductor starts a dead Engineer again](20261221151449-conductor-starts-a-dead-engineer-again.md).
The Engineer of card 741 chose the key of the stop.

## Context

A Card that someone closes in Build stays in the Build column. Conductor stopped its Engineer. Then the Build queue saw
a Card in Build with an ended session, and started a new Engineer. Each stop had the key `<card>:stop_engineer`, so
ObanUniqueJob dropped the second stop as a repeat of the first.

## Decision

1. **The Build queue leaves out a Card whose work is over.** It reads `Conductor.Core.Work.over/2`, the one rule that
   already stops the Engineer. So the queue and the stop never disagree.
2. **A stop names a session that started after an earlier stop.** `CommandPicker.after_end/2` gives the key
   `<card>:stop_engineer:<start>`, where the start is the job id of the Card's newest start. The first stop keeps
   `<card>:stop_engineer`, so the jobs that were saved before still match.

## Alternatives

- **Move a closed Card to Done.** Rejected: Done means merged and shipped.
- **Name the newest start in each stop.** Rejected: the step into Done deletes the start jobs of the Card. The key then
  changes, and each merged Card gets a second stop.
- **Only a new key for each stop.** Rejected as the only change: Conductor would start and stop an Engineer in a loop.

## Consequences

- A closed Card takes no place of the Engineer limit. A Card that someone opens again waits at its Board place.
- A second Engineer on a closed Card, such as one that the TechLead restarts, ends at the next pass.
