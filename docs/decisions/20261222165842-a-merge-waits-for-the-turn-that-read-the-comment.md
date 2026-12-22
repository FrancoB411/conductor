# A Merge Waits for the Turn That Read the Comment, and a New Copy Puts Back the Stopped Jobs

**Date:** Tue 2026-12-22

**Status:** accepted. The TechLead made the two picks in
[card 696: Conductor merges only after the Engineer has acted on the newest comment, and a Deploy starts a stopped code review again at once](https://git.dendral.net/dendral/conductor/issues/696),
and the Owner approved the Card.

## Context

The TechLead asked an Engineer for one more push on a green Card. Conductor merged the old commit 58 seconds later, so
four approved changes missed the merge. A Deploy stopped a code review, and its Card waited 12 minutes for Lifeline.

## Decision

1. **The Check `CommentAnswered` waits until the Engineer ended the turn that read the comment.** The writer of the
   comment does nothing more.
2. **The Fact comes from the job queue and the hooks of the session.** The job of each notice says when Conductor typed
   the comment, and the `Stop` hook says when the turn ended. Both outlive a restart, so the Fact needs no table.
3. **The copy that takes the lock puts back each `executing` job before Oban starts.** Only the holder of the lock runs
   jobs, so each such job lost its process.

Rejected alternatives:

- **The TechLead moves the Card back, or marks the pull request as a draft, before each comment.** A person must
  remember it each time.
- **A fixed wait after each comment.** It is too short for a long turn, and too long for a comment that needs no push.
- **The Deploy waits until no review runs.** Reviews can follow each other, so a Deploy could wait for a long time.
- **A shorter `rescue_after` of Lifeline.** Lifeline would then start a second copy of a review that still runs.

## Consequences

- A turn that ends while a background job of the Engineer still runs counts as an answer.
- A comment that comes while Conductor restarts gets no notice, as before
  ([An Input reaches the Engineer](20261205222218-inputs-reach-the-engineer.md)), so no merge waits for it.
- When Oban discards a notice after its 3 tries, no turn read the comment, so the merge still waits. The failed Command
  gives a `conductor-error` Stop. The wait ends when a new session of the Engineer reads the Card, or when no Engineer
  runs. A restart of Conductor changes none of this.
- A job that a stop took in its last try runs once more: a stop is no failure of the Command.
