# 0027: A Migration Cancels the Old-Form Moves at the Deploy

**Date:** Thu 2026-12-03

**Status:** accepted. On conductor#79, the Owner approved the cancel, with no wait on a count: "yes". This record
replaces the count of item 7 of [0023](0023-commandpicker-laws-with-lynx.md).

## Context

conductor#64 made the move Card Command carry its column. ObanUniqueJob still ran the old form, which had the column
only in the fingerprint. A move job runs within seconds, so almost no old-form job is left.

## Decision

1. A migration cancels each old-form move job that has not run. The deploy runs it before Oban starts.
2. The migration removes the saved column of each such Card, and keeps its other Facts. The next Column Fact then
   changes the Card's Facts. The StateKeeper publishes the Card's Event, and the CommandPicker picks the move again in
   the new form.
3. The migration may write `card_states` and `oban_jobs`, past boundary rule 11. Rule 11 guards the running app. The
   migration runs once, before the StateKeeper and Oban start.
4. The Engineer removes the old-form clause and the count `old_form_moves/0`.

Rejected: a `perform/1` clause that cancels an old-form job when Oban runs it. That clause keeps old-form code.

## Consequences

- No `shortcut:` tag names conductor#79.
- The migration changes production data once. A revert does not run a cancelled job again.
- Each such Card gets one extra Event after the deploy. ObanUniqueJob drops each picked Command that a job holds
  already.
