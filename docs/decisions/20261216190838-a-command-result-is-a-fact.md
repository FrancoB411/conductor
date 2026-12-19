# A Command Result Is a Fact, and an Unread Fact Is Unknown

**Status:** accepted. The Owner approved the root-cause map of milestone 12, "Show Conductor's true state", and the
TechLead filed
[card 491: Conductor's Commands write their result as a Fact, and an unread Fact is unknown](https://git.dendral.net/dendral/conductor/issues/491).

## Context

Conductor's own Commands wrote no Fact back: only a Sensor's next read showed their change. So the Stops read Facts
older than the Command. Dendral-Platform#863 got a `merge-not-run` Delay one second after Conductor merged it. Cards
got `session-not-ended` right after their merge, before the `stop_engineer` of the same pass ran. The `card` query
showed `Review` after a move back to Build, and no column after `put_in_draft`. A Fact that the StateKeeper had not
read yet read as empty: before the first Build queue after a deploy, and with required checks of an older commit, a
Card got `no-reason`.

## Decision

1. **ObanUniqueJob's log of each run is also its result.** In the call that writes the Action log, the StateKeeper
   turns each run that is done into the Facts of its Card (`Conductor.Core.CommandResults`). The entry carries the
   job's args, so the result knows the column of a move and the head of a merge.
2. **A move, a move into Build and a put in Draft give a `Column` Fact,** as the Board Sensor would. The `card` query
   reads it with no change. A Sensor's newer Fact replaces it, so the Owner's moves still win.
3. **A merge and a `stop_engineer` give a Fact in memory only:** the StopRecorder keeps the merged head while the
   Card's walk stays in Review, and the ask to end the session while an Engineer runs on the Card. A restart drops
   them; the Sensors read the change again.
4. **A merge that only updated a branch behind master gives `{:ok, :branch_updated}`,** logged as
   `done: :branch_updated`, so only a real merge reads as merged.
5. **A Fact that the StateKeeper did not read is `:unknown`,** and the Stops never start `no-reason` from it: the Card
   keeps its open Stop. `Conductor.Core.Stops.Known` holds this step of the Rules, so Lynx translates it and Lean proves
   its laws.

Rejected: put the merge into the saved `pull_request` Fact. The walk would step into Done before the Sensor read the
merge, and a Sensor read that started before the merge would step it back. Rejected: a new key of the saved Facts for
the results. A RollBack starts the old code on the database, and the old code cannot read a key of `card_states` that
it does not know (`StateKeeper.CardTable`). Rejected: prove all of `Conductor.Core.Stops` in Lean. It reads times and
texts that Lynx would translate with the whole standard library; the property test checks `changes/3` instead.

## Consequences

- `session-not-ended` starts only after its `stop_engineer` is done and the session still runs, so it no longer marks
  each Card for one pass after its merge.
- A stale Board read that started before a move can still show the old column until the next read.
- The laws job checks the laws of the Stops with the laws of the CommandPicker, in one run of Lean.
