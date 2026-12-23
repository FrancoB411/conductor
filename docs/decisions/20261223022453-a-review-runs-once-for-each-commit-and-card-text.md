# A Review Runs Once for Each Commit and Card Text, and Only a Push Spends a Fix Try

**Date:** Tue 2026-12-22

## Context

[A verdict stands for the Card text and the own change](20261221071638-a-verdict-stands-for-the-card-text-and-the-own-change.md)
made a change of the Card's text a request to run the code review again, keyed with the Card's `updated_at`. Gitea
moves `updated_at` at each new comment too. On 2026-12-22 the TechLead changed the text of this Card once:
[card 656: The landing page at conductor.dendral.net says what Conductor does that an agent alone cannot, for the v0.2.1 launch, instead of only listing its four features](https://git.dendral.net/dendral/conductor/issues/656).
Three comments followed, so Conductor reviewed one commit three times in two minutes. Each review counted as a round,
so the last one gave `stop`, and the Engineer had pushed nothing.

## Decision

The TechLead chose option A of
[card 707: Conductor reviews a commit once for each change of the Card's text, and the review spends no fix try, instead of once for each new comment until the tries are gone](https://git.dendral.net/dendral/conductor/issues/707):

- **The digest of the new text keys the request.** A comment does not change the digest, so it asks for no review.
- **A text that a review of the same commit read before asks for nothing.** The `CodeReview` Fact holds the digest of
  each such text (`specs`). Without it, a change to a new text and back again would review the old text twice.
- **The round counts the reviewed commits, not the reviews.** One more review of a commit keeps its round, so only a
  push spends a fix try. This holds for a request by `run_check_again` too.

Rejected:

- **B. Wait until the running review ends before a new request.** A comment after the start of the review still moves
  `updated_at`, and the count of the rounds stays wrong.
- **C. Hold each comment during a review.** It relies on people and on Conductor's own comments.

## Consequences

- The TechLead can answer a question and change the Card, and the Engineer keeps each fix try.
- The number of reviews of one commit has no fixed limit: each new Card text and each request of a person gives one.
  A person makes each of them, so no loop can.
- The blocking set still shrinks from one review to the next, also between two reviews of one commit.
- The `review_scores` table holds one row for each Card, commit and round. So the Score of a second review of one
  commit stays in its comment only, and the weekly refactor list reads the first Score.
- After the deploy, a change of the Card's text whose old request still waits can get one more review, once.
