# A Review Answers the Request to Run It Again, and the Review Runs in Build

## Context

On 2026-12-15 the code review of commit 544dfbab of [conductor#470](https://git.dendral.net/dendral/conductor/issues/470)
failed one row with fix tries left, and Conductor showed the Card in Build. The Engineer answered the row in the pull
request text, with no new commit. The TechLead ran `CodeReviewPassed` again twice and `ReviewNotFailed` again once.
Each request answered `ran_again`, and no review ran. The Card waited for 25 minutes, until an Engineer pushed a commit
only to get a review.

The cause ([conductor#473](https://git.dendral.net/dendral/conductor/issues/473)): a failed review with fix tries left
stops the walk at `ReviewNotFailed`, in `BuildToReview`. So the walk never reached `CodeReviewPassed` in `ReviewToDone`,
and never read the request. The CommandPicker also picked the review for a Card in Review only.

A request must end when its review comes, or it wakes again at the next failed review, such as a review of a later
push. So the walk must tell which review answers which request.

## Decision

1. **A request to run `CodeReviewPassed` again sets a failed review aside in Build.** While no review answers the
   request, the stop at `ReviewNotFailed` becomes the stop of `CodeReviewPassed`: its fix, the review of the newest
   commit, keyed with the time of the request. The Card stays in Build, and the CommandPicker picks the review in
   Build too.
2. **The review names the request it answers.** A review that runs for a request ends its marker with
   ` again=<time of the request>`. That review ends the request, in whatever order the StateKeeper gets the two Facts.
   A failed answer keys the Fresh Start with the same time, so the Engineer gets one for each failed review.
3. **A request that runs nothing says why.** The API answers 409 with the reason, and the StateKeeper keeps no request
   for a Check that the walk does not reach.
4. **The law `RunAgainRunsTheFix` keeps the class.** A property checks the walk, its Events and the CommandPicker over
   generated Card states. Lean proves the CommandPicker's part for every Event, over a table of each fix at the Stage
   where its Check stops a Card, which a test compares with the Transitions.

Rejected:

- **`ReviewNotFailed` passes while the request waits, so the Card goes to Review.** ObanUniqueJob keys the Fresh Start,
  the comment of a move back and the commit statuses by the commit. A second failed review of the same commit would
  then drop all three, and the statuses would show the review as passed.
- **The marker holds the time of the review, from the Clock.** A Command may not call the StateKeeper, which holds the
  Clock, so the review cannot read the time.
- **Any new review ends the request.** Then the order of the review Fact and the request Fact changes the walk, which
  breaks the law that one Fact of each kind gives the same walk in any order (docs/laws/core.md, section 1.1).

## Consequences

- An answer in the pull request text gets a review in about one Poller pass, with no commit and no CI run.
- A review that answers no request, such as the review of a later push, never wakes an ended request.
- A request after a restart of the StateKeeper is gone, as before: requests live in memory only. A marker of an older
  review has no `again`, and reads as before.
