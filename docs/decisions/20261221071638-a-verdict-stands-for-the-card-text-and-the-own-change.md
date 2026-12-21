# A Code Review Verdict Stands for the Card's Text and the Pull Request's Own Change

## Context

[A passed review carries to the same diff](20261219175435-a-passed-review-carries-to-the-same-diff.md) keyed the carry
on the Card spec, the text of each `RULE` row at master, and Gitea's diff with its blob ids and line numbers. Master
changes guides and the files of open pull requests often. So the carry missed: conductor#546 passed round 1, and then
got rounds 2, 4 and 6 from the Reviewer after branch updates. After a pass the blocking set is empty, and a later round
can only shrink it, so those rounds could not change the verdict.

A change of the Card's text made no old verdict stale. ReviewCode took a commit as reviewed once any review of it
existed. So after the TechLead amended a Card to clear a row that no code could meet, the Card waited for a push or a
`run_check_again` by hand ([conductor#651](https://git.dendral.net/dendral/conductor/issues/651)).

## Decision

The TechLead chose option A of card 651:

- **The carry key is the Card spec and the pull request's own change.** The fingerprint
  (`Conductor.Core.CodeReview.inputs/1`) hashes the Card spec and the reviewable diff with no `index` line and no line
  numbers in a hunk header (`CodeReview.own_change/1`). It leaves out the `RULE` rows of master: a change of them after
  a pass cannot change the verdict.
- **The marker records the digest of the Card text that the review read** (`spec=`).
- **A change of the Card's text after a failed review of the newest commit is a request to run `CodeReviewPassed`
  again**, at the time of the change: the Card's `updated_at`. The walk reads it from the Facts it has
  (`Conductor.Core.Lifecycle.ReviewAgain`), with no new Fact. The review that answers it reads the new text, so its
  digest matches and the request ends. A change after a pass or a `stop` asks for nothing.

Rejected:

- **B. Never review after a pass.** A real change of the pull request after a pass must get a review.
- **C. Keep the carry as it was, and run `run_check_again` by hand after each amendment.** It relies on the TechLead
  remembering, which failed on 2026-12-20 and 2026-12-21.

## Consequences

- An update of the branch from master keeps a pass, even when master changed a `RULE` row or the line numbers of the
  pull request's files. The carry trusts Gitea's merge of the context lines.
- A Card amendment after a failed review gets its review in about one Poller pass, with no Engineer turn.
- A rerun after an amendment blocks only rows that blocked before, so a newly added Definition of Done line gives
  advice only. That is the review's rule.
- A marker written before this decision holds a fingerprint with the `RULE` rows in it, and no `spec`. Each open pass
  gets one more Reviewer call after the deploy, once. An old failed review never reruns on a Card change.
- Gitea moves the Card's `updated_at` at each comment too. A comment that comes while the rerun is queued gives a new
  key, so the same Card text can get a second review. The 3-review cap still bounds it.
