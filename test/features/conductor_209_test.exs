defmodule Conductor.Features.Conductor209Test do
  # Pending stubs of card 209: the build fails on each break of a rule that the guides say a check keeps: Transition
  # names, marker posts and the Clock's time, and the timer scan of card 206 (Part 2). The Card turns each stub into a
  # Cabbage test first, then builds until it passes (conductor#138). The feature file says Check, the word of card 54.
  use Conductor.PendingFeature, file: "conductor-209.feature"

  # Card: http://127.0.0.1:3000/dendral/conductor/issues/209
  # Design: guides/architecture/ui-and-operations.md#5-ci-checks-and-code-boundaries (line 82), "Rule and term
  # parity": every Transition module names only Check modules that exist.
  # Build: test/architecture/term_parity_test.exs holds the term check of card 54; add the Transition check to it or
  # beside it: each module of lib/conductor/core/lifecycle/transitions/ lists only modules of lifecycle/checks/ that
  # exist, in the order of the tables of guides/architecture/card-lifecycle.md.
  # Prove: given a fixture Transition that lists a Check with no module, when the parity test runs on it, then it
  # fails and names the Transition and the Check; on master it passes.
  # Capacity: none. Laws: none.
  @tag card: 209
  pending "A Transition names a Check with no module"

  # Card: http://127.0.0.1:3000/dendral/conductor/issues/209
  # Design: guides/architecture/changing-code.md#choosing-the-check-tool-at-the-boundary (line 81): the Credo checks
  # OnlyClockUpdatesTime and NoNowOption.
  # Build: credo/checks/only_clock_updates_time.ex and credo/checks/no_now_option.ex, listed in .credo.exs, with their
  # tests in test/credo/checks/ (test/test_helper.exs loads the checks); warn first where master has a break (the
  # Expand and Contract rule of the shared changing-code guide).
  # Prove: given a fixture module other than the Clock Sensor that calls StateKeeper.update_time/1, when the check
  # runs, then it fails and names the module and the line; a :now option fails NoNowOption the same way.
  # Capacity: none. Laws: none.
  @tag card: 209
  pending "A module sets the time outside the Clock"

  # Card: http://127.0.0.1:3000/dendral/conductor/issues/209
  # Design: guides/architecture/loop-and-state.md#6-timers (line 156), "Each timer has one entry".
  # Build: credo/checks/timer_calls.ex, like credo/checks/only_clock_reads_time.ex, and the scan file
  # test/support/gap_scan/timers.ex with the kind of each timer by its key (module, function, call and message); the
  # Card renames Harness.Check.TimerWarner in the guide to the built name.
  # Prove: given a fixture module that adds Process.send_after with no entry and no kept item, when the scan runs, then
  # it fails and names the module, the function and the line; each timer of lib/ on master has an entry.
  # Capacity: none. Laws: none.
  @tag card: 209
  pending "A new timer with no entry fails the build"
end
