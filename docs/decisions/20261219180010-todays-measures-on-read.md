# Today's Six Measures Are Computed on Read, From Gitea, the Stops and the Action Log

**Date:** Sat 2026-12-19

**Status:** accepted. The Owner decided the six measures and their goals on 2026-12-18, with the mockup
`test/visual/designs/progress-motion.html`, and on 2026-12-19 that the Engineer limit keeps following the real change
failure rate. The TechLead wrote the design in
[card 581: The StateKeeper computes today's six Performance measures by the hour at each read, instead of nine measures saved after each day and week ends](https://git.dendral.net/dendral/conductor/issues/581).
It replaces items 1, 3 and 4 of [Measures from recorded data](20261207190000-measures-from-recorded-data.md).

## Context

The tray of the Progress page showed nine measures of closed periods only, so the Owner saw today only tomorrow. The
change failure rate counted a later merge whose title starts with `Revert` or `Fix`. Our merges never have such a
title, so the rate was always 0, and the Engineer limit, which follows it, never moved. The time to restore measured
every Stop, not a restore. The merge history kept only 100 merges of each kind, and its `build_at` was a second copy of
the move into Build.

## Decision

1. **Six measures.** Speed: Cards merged per hour (2 or more), lead time (median, under 3.5 h), and CI wait per Card
   (p90 of its `ci-running` Stops, under 20 min). Reliability: Delays (0), change failure rate (under 15%), and Owner
   messages per Card (under 1).
2. **One function computes them for any period** (`Conductor.Core.Measures.compute/1`). The StateKeeper calls it at
   each read for today, and slices today into hours from the Owner's midnight (`hourly/2`). The two counts cover their
   own hour. The four others cover the Cards merged from midnight to the end of that hour. The saved day and week use
   the same function.
3. **The merges come from Gitea, not from a copy.** The Measures Sensor reads the pull requests that Gitea merged in
   the period, and master's statuses on each merge commit. A red master after a merge is a failed change, because each
   merge deploys.
4. **A Card starts at its first move into Build in the Action log**, or, for a Card that the Owner dragged into Build,
   at the first start of its Engineer.

## Alternatives

- **Keep the saved weeks and add a second path for today.** Rejected: two code paths compute the same measure, and the
  change failure rate stays 0 for the Engineer limit.
- **Also compute the week on read and delete the `measures` table.** Not now: the Engineer limit, the Controls page and
  the `measures` query read the saved week.
- **The start from the Gitea timeline, or from `merge_times.build_at`.** Rejected: a `project_board` item does not name
  its column, and `build_at` is a copy.

## Consequences

- The Engineer limit follows a real change failure rate: over 25% it loses one Engineer each week.
- The tray shows a merge up to 10 minutes late, and after a restart only after the next pass of the Measures Sensor.
- An Owner drag into Build starts the lead time at the Engineer's start, so it leaves out the wait for an Engineer.
- A merge commit whose CI still runs counts as not red until a later pass reads it red.
- A pull request whose body names no Card on its first line counts in no measure.
