# 0027: A Migration Cancels the Old-Form Moves at the Deploy

**Date:** Thu 2026-12-03

**Status:** accepted. The Owner approved the cancel on conductor#79 (Wed 2026-12-02, late evening, EST): cancel any
old-format move job, delete the old-format code, and wait on no count. This record replaces the count of item 7 of
[0023](0023-commandpicker-laws-with-lynx.md): conductor#79 does not read `old_form_moves/0`, and removes it.

## Context

conductor#64 made the move Card Command carry its column (expand). ObanUniqueJob kept a clause for a move job in the
old form, with the column only in the fingerprint, and the StateKeeper counted those jobs, so the contract Card could
wait until the count was 0.

A move job runs within seconds, so old-form jobs are almost surely gone. The Owner chose to cancel any that are left
and to remove the old form, with no wait on the count.

Three facts shape the cancel:

- The start of Conductor runs the migrations before Oban and the StateKeeper start (`Conductor.Application`).
- The StateKeeper reads the saved Facts of each open Card when it starts, and publishes no Event for a Card whose Facts
  did not change (docs/decisions/0011-facts-in-sqlite.md). So the CommandPicker does not pick a cancelled move again by
  itself.
- Boundary rule 11 (`guides/architecture/boundary.md`) lets only the StateKeeper and Oban call `Repo`, and Oban only
  its own jobs table.

## Decision

1. **A migration cancels the old-form moves.** `CancelOldFormMoves` sets each move job of ObanUniqueJob that has no
   `column` and has not run to `cancelled`. It runs once, at the deploy, before Oban can run the job.
2. **The same migration removes only the saved column of each such Card** (`json_remove(facts, '$.column')`). It keeps
   the other Facts, so the Card's FailedCommits survive and no FreshStart comes one failure late. The Board Sensor
   sends the pull request first and the column last; the column then changes the Card's Facts, and the StateKeeper
   publishes the Card's Event. When the Card still needs the move, the CommandPicker picks it again in the new form.
   Oban's uniqueness does not count a cancelled job, so ObanUniqueJob keeps the new job.
3. **A one-time data migration may write `card_states` and `oban_jobs`, past boundary rule 11.** Rule 11 guards the
   running app: one owner for each store, so no two modules write it at the same time. The migration runs once, at the
   start of the deploy, before the StateKeeper and Oban start, so no owner of either store runs yet. It is a data
   change, not a module of `lib/`, and no module calls it. The StateKeeper reads the row it changed when it starts.
4. **The old form leaves the code.** ObanUniqueJob keeps one `params/2` clause for the move: the one that reads
   `column`. The StateKeeper loses `old_form_moves/0`, and `mix.exs` loses its `mix_unused` entry.

Rejected: a `perform/1` clause that returns `{:cancel, reason}` for an old-form move. It cancels the job when Oban
runs it, with no migration, but it keeps old-form code in ObanUniqueJob, and the Card removes that code.

## Consequences

- No `shortcut:` tag names conductor#79.
- The migration changes production data once: a cancelled job stays cancelled, and `down/0` changes nothing.
- A Card whose saved column the migration removes gets one extra Event after the deploy. The CommandPicker can pick its
  other Commands again too; ObanUniqueJob drops each one whose fingerprint a job holds already.
- The migration is the one place outside the StateKeeper and Oban that writes their stores. A later data migration
  follows the same rule: it runs before the owners start, and it changes no more than its Card needs.
