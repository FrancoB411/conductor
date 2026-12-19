# A Passed Code Review Carries to a Commit with the Same Inputs

**Date:** Sat 2026-12-19

## Context

[The code review never loops](20261204205500-code-review-never-loops.md) keys each review on its commit alone. Its
marker records a fingerprint of the commit, the Card spec, the guides, the prompt and the model, and no code reads
that fingerprint. Each update of a green branch from master makes a new commit, so the merge queue gives each green
Card one more call to the Reviewer for each update. That call cannot change the verdict: after a pass, the blocking set
is empty, so each later round passes too ([conductor#590](https://git.dendral.net/dendral/conductor/issues/590)).

## Decision

The TechLead chose option A of card 590:

- **The fingerprint holds what the review reads, and no commit.** It is the hash of the Card spec, the key and the
  text of each `RULE` row, and the reviewable diff (`Conductor.Core.CodeReview.inputs/1`). It leaves out the prompt
  and the model: a change of them never samples a commit again, as before.
- **A pass carries to a commit with the same fingerprint.** When the newest review of the Card passed with the
  fingerprint of the newest commit, ReviewCode writes that pass again for the commit, and calls no Reviewer. The
  comment names the commit of the pass, and has no rows and no Score row. A request to run `CodeReviewPassed` again
  always calls the Reviewer.
- **A failed or stopped review never carries.** The Engineer's fix changes the diff.

Rejected:

- **B. `CodeReviewPassed` passes after any pass of the pull request.** It breaks "one review for each commit": a later
  push of the Engineer gets no review.
- **C. A merge of master into the reviewed commit carries the pass.** It needs a new GitHost callback that reads the
  parents of the head, and a new field of the PullRequest Fact.

## Consequences

- A green Card in the merge queue gets no new Reviewer call when master changed no file of its pull request.
- Gitea's diff holds line numbers of master. When master changes a file of the pull request, the diff changes, and
  the Reviewer runs. That is the safe side.
- A marker that Conductor wrote before this decision holds a fingerprint with the commit in it. No later review matches
  it, so the first review after the deploy calls the Reviewer, as before.
- A carried pass adds no Score row, so the Score list counts each review once.
- The `CodeReview` Fact gains the field `inputs`. The Fingerprinter hashes the Fact, so each Card runs
  `CodeReviewPassed` once more after the deploy.
