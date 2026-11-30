# 0010: The StateKeeper Saves the Facts of Each Open Card in SQLite

**Date:** Mon 2026-11-30

**Status:** accepted. It closes the second shortcut of [0003](0003-walking-skeleton-loop.md): the StateKeeper kept its Facts in memory.

## Context

`dendral/conductor#37`: the StateKeeper kept the Facts of each Card in memory. After each restart of Conductor, the walk of every Card started from nothing. So the StateKeeper published an Event for every Card again, and the CommandPicker picked again. Only the unique job of ObanUniqueJob stopped a second move or merge, and the `tmux` check stopped a second Engineer. Conductor restarts with each merge to its `master` until Deploy ships.

`guides/architecture/loop-and-state.md` named the store `card-states` and a rebuild from the GitHost marker comments when the store is missing. `modules.md` and `capacity.md` give the StateKeeper its tables in the Repo, Conductor's SQLite database.

## Decision

1. **The store is the `card_states` table in the Repo.** It holds one row for each open Card: the Card, its Facts as JSON, and the time of the last write.
2. **The StateKeeper writes a Card's row each time the Card's Facts change, and deletes it when the Card reaches Done.** So the table holds the open Cards only.
3. **The row holds the Facts, never the walk.** At start, the StateKeeper reads every row and computes each walk from the Facts again (`loop-and-state.md`: no separate copy of the Stage). A Card whose Facts did not change while Conductor was down gives the same walk, so the StateKeeper publishes no Event for it.
4. **The reconcile rebuilds a missing row, not the marker comments.** The Board Sensor reads every Card within 10 s, so a Card with no row gets its Facts at the next reconcile, as before this record.
5. **`make start` migrates the database** (`mix ecto.migrate`) after the build. Conductor runs in `dev`, where the app runs no migration at start.

## Alternatives

- **A file on disk, `card-states`, as the guide said.** Rejected: the Repo already exists and holds Oban's jobs, and the guides give the StateKeeper its tables there.
- **A rebuild from the GitHost marker comments.** Rejected for now: the reconcile already reads every Fact again. A later Card adds it, if the reconcile is not enough.
- **Save the walk too.** Rejected: the walk is a pure function of the Facts, and a saved copy can disagree with them.

## Consequences

- A restart of Conductor publishes no Event and picks no Command for a Card that did not change.
- A Card that changed while Conductor was down gets one Event at the next reconcile.
- Only the StateKeeper calls `Repo` for this table (`boundary.md`, rule 11). `test/architecture/only_state_keeper_stores_test.exs` fails on any other module of `lib/` that calls `Repo` or names the table.
- A Card in Done stays in the StateKeeper's memory until the next restart, as before this record.
