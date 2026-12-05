# The Timer Scan Is a Test, Not a Credo Check

**Status:** accepted. The Engineer of conductor#209 made this choice; the Owner checks it at the pull request review.

## Context

Conductor#209 builds the timer scan of guides/architecture/loop-and-state.md, section 6: each timer of `lib/` has one
entry with its kind in `test/support/gap_scan/timers.ex`, and a timer with no entry fails the build. The Card's
Platform Standard named a Credo check for the timer calls, like `credo/checks/only_clock_reads_time.ex`. A Credo check
sees one file at a time and keeps its rule in its own code. The timer scan needs the whole list of entries, and the
guide puts that list in `test/support/`, which `mix credo` does not compile.

## Decision

1. **The timer scan is an ExUnit test.** `test/architecture/timers_scan_test.exs` runs
   `Conductor.GapScan.Timers.check/0` over every file of `lib/`. It fails on a timer with no entry, and on an entry
   with no timer, so the list never holds a timer that is gone.
2. **It finds the timers with the walk of the Credo checks.** `Conductor.Check.Calls` (`credo/checks/calls.ex`) gives
   each call with its module and, new with this Card, the function that holds it. So the Credo checks and the scan
   read code the same way, with aliases resolved. The marker posts test uses the same walk.

We rejected a Credo check that reads the entries from `test/support/` at run time: it would load a test file into
the dev build of `mix credo`, and split the one list between two tools.

## Consequences

- `mix test` runs the scan, so `mix precommit` and CI both fail on a timer with no entry.
- A new kind of timer call is a new clause of `Conductor.GapScan.Timers`, not of a Credo check.
