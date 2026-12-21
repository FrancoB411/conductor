# The Code Review Runs After the First Green CI, Before the Branch Update

**Status:** accepted. The Owner picked it in
[card 630: Conductor runs the code review right after the first green CI](https://git.dendral.net/dendral/conductor/issues/630):
"I like the simpler idea of running the review after the first green CI." It changes the order that
[Code review never loops](20261204205500-code-review-never-loops.md) assumed, and keeps each of its rules.

## Context

The review was Check 2 of `ReviewToDone`. `MasterCurrent`, the last Check of `BuildToReview`, came before it. So a green
Card first waited for its merge-queue turn. Conductor updated its branch, and CI ran again. Only then did the review
run. The CI audit of 2026-12-20 found that the review failed in 6 of the last 15 merged Cards. Each failure wasted the
update run, and the fix needed another update and another run. A review takes about 1 minute. A PR QA run takes about
17 minutes.

## Decision

1. **`NoShortcuts` and `CodeReviewPassed` move to `BuildToReview`, after `CIGreen` and before `MasterCurrent`.** The
   review still sees only green code and only the newest commit. `ReviewToDone` keeps `Reversible`,
   `PullRequestMerged` and `Shipped`.
2. **`MasterCurrent` waits on outside work.** The walk runs the Checks that only read Facts before the Checks that wait
   on outside work. `MasterCurrent` reads only Facts, but its pass waits on the branch update that the merge queue runs
   on the GitHost. The update is costly and the review is cheap, so `MasterCurrent` joins the outside group, and the
   walk runs it last.
3. **A passed review carries over the branch update**, as
   [A passed review carries to the same diff](20261219175435-a-passed-review-carries-to-the-same-diff.md) says. So the
   order adds no review.
4. **A restart keeps no copy of the review.** The review lives on Gitea, in its comment and marker. Since
   [State from Gitea and the job queue](20261220230244-state-from-gitea-and-the-job-queue.md), the StateKeeper starts
   with no Card and reads each Card from Gitea. The GitHost Sensor reads the review before the pull request, so the
   walk that first sees the green pull request also sees its review. ObanUniqueJob keys `review_code` by its Card
   and commit, so a restart runs no second review of a commit. The TechLead gave these rules in a comment on card 630.

## Alternatives

- **A review in parallel with CI on each push.** Rejected: about 1.1 more reviews for each Card, and a pass of a
  half-done commit ends the blocking rows too early.
- **A review after the cheap `checks` job only.** Rejected for now: the same half-done risk. Measure this order for a
  week first.

## Consequences

- A failed review costs about 1 minute after the first green CI, not a merge-queue wait and a 17 minute CI run.
- The `Review` column holds only Cards whose review passed. A Card under review shows in `Build`. A Card whose review
  spent its fix tries waits in `Build` for the Owner, with the Stop `owner-decision`.
- The merge queue holds only reviewed Cards, as GitHub merge queues and Gerrit do.
- The CommandPicker picks the review and the search for shortcut tags only in Build.
