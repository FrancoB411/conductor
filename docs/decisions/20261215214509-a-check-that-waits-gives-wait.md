# A Check That Waits Gives Wait, and Conductor Posts It as Pending

**Status:** accepted. The TechLead filed conductor#470 after five false red-check tries in one hour. The Engineer of
conductor#470 made the choices below; the Owner checks them at the pull request review.

## Context

A Check had two results, Pass and Fail. So "not yet" and "failed" shared one result, and Conductor posted both as a red
`failure` status (point 5 of [Check and the Check template](20261205071115-check-and-check-template.md)). While CI
waited in the queue for a runner, `conductor/CIEnded` was red on the commit. A reader of the commit statuses counted
each red status as a failed try, and Engineers spent turns to prove that nothing had failed.

## Decision

1. **A Check has a third result, Wait.** A Check gives Wait when it does not pass only because outside work still
   runs: CI that runs or waits (`CIEnded`, `RequiredChecksReported`), a GitHost read of the newest commit that the
   Sensor has not made yet (`CommitMatches`), a code review or a shortcut search of the newest commit that has no
   result yet (`CodeReviewPassed`, `NoShortcuts`), and a merge that has not come (`Reversible`, `PullRequestMerged`).
   A Check gives Fail when a party must fix something: red CI, a failed review, a tag that stays, a conflict.
2. **The walk treats Wait as it treats Fail.** The Card does not move, and the fix Command is the same. Nothing else in
   the lifecycle changes.
3. **Conductor posts Wait as `pending`, with the description `waits`.** So a red `conductor/` status always means a
   failed Check.
4. **The CI result leaves out the `conductor/` statuses.** It did so before this record; a test of conductor#470 keeps
   it.

Rejected alternatives:

- **Post no status for a Check that waits.** The Owner then sees no reason on the pull request while the Card waits.
- **Post Fail as `pending` for each Check with no fix Command.** `CodeReviewPassed` with a spent review budget has no
  fix Command and is a real stop for the Owner, so the fix Command does not tell a wait from a failure.

## Consequences

- `test/conductor/core/lifecycle/wait_test.exs` runs every Check on Facts where its outside work runs, and fails when
  one gives Fail. It also fails when a new Check is in neither of its lists, so the author of each new Check decides
  whether it waits.
- A Check result is `:pass`, `:fail` or `:wait` (`Conductor.Core.Lifecycle.CheckTemplate`).
