# Conductor Reviews Each Commit Once, and the Blocking Set Can Only Shrink

## Context

Since Fri 2026-12-04, 10:17 AM EST, Conductor merges each green reversible Card on CI alone
([ADR 0024](0024-two-owner-approvals.md)). The Owner wants a review before each such merge, against the Card and the
guides, that never loops (conductor#165). The harness review of Dendral-Platform#720 ran five rounds: its open finding
set, a fresh full sample on each push, vague quality words and no budget on rounds made each round find new problems.
Research shows that no tool makes a model's review repeatable, even at temperature 0, so a full re-review is a source
of findings, not a stop condition. The Owner: "the signal step is the case that I'm trying to avoid being possible."

## Decision

The Owner approved the design of conductor#165 on Fri 2026-12-04. Conductor makes a loop impossible; it does not detect
one:

- **The reviewer advises, in one bounded call.** One turn, no tools, a time limit (`Conductor.Adapters.Reviewer`). It
  never edits code. The Card, the listed guide sections and the diff go in the prompt.
- **One review for each commit.** The walk picks `review_code` only while no review of the newest commit exists, and
  the Command checks the Card's comments again before it calls the Reviewer. The marker records the fingerprint of all
  inputs (the commit, the Card spec, the commit of each guide, the prompt and the model). A review is keyed on its
  commit alone: a change of the Card spec, a guide, the prompt or the model never samples a commit again, because the
  Owner's approvals already say that a changed Card goes on.
- **A closed checklist** of `DOD n`, `SCENARIO n` and `RULE <guide>#<anchor>` rows from a fixed list in
  `Conductor.Core.CodeReview.Checklist`, and one Score row. Every other row is dropped. No design row.
- **A Fail row blocks only with a citation that a plain code check verifies:** its quote is in the text of its own row,
  and it names a line of the diff. Otherwise it is advice.
- **The blocking set can only shrink:** from round 2 on, a row blocks only when it blocked in the round before.
- **A budget of 2 fix tries.** After each failed review, the Engineer gets a Fresh Start with the review comment. When
  the third review still blocks, Conductor does not merge; the Card waits in Review with a Stop of the cause
  `owner-decision`.
- **The Score is recorded, not a gate.**
- **Only Conductor's own comments count.** The GitHost Adapter gives the comments of the account of its read token
  only, so no Engineer writes a marker that passes its own review.
- **The ReviewCode Command calls the pure functions of `Conductor.Core.CodeReview`.** The Commands boundary gains Core
  as a dependency. A Command runs the review, so it needs the checklist before the Reviewer runs and the judgment after.
  Core stays pure, and no rule of the Boundary guide forbids a Command to call it.
- **`lib/conductor/core.ex` joins the modules that the dependency check leaves out.** It only declares the boundary
  of Core and lists what Core exports. `Conductor.Core.CodeReview` and `Conductor.Core.ToDo` (conductor#83) bring the
  list to 11, and each is used outside Core. A mass export by a shared name prefix would export more than Core means
  to. The check leaves it out, as it leaves out `lib/conductor/commands.ex` and
  `lib/conductor/runtime/command_modules.ex`, which only list the Commands.
- **The saved Facts of a Card hold no code review.** The GitHost Sensor reads it from the comments on each pass. A
  RollBack starts the old code on the saved Facts, and the old code cannot read a key that it does not know.

## Consequences

- Each reversible Card waits for one review after CI before it merges: one more Poller pass, and one model call for
  each commit that reaches Review.
- A later round can still find a real new fault; it stays advice in the review comment, and CI catches what breaks a
  test.
- A finding with a wrong quote or line is advice, also when it is right. The reviewer prompt asks for exact quotes.
- The Fresh Start of a failed review replaces the Fresh Start of red CI for the same Event, so the Engineer gets one.
- After a RollBack, a queued `review_code` job has no Command in the old code: Oban fails it until it gives up. Nothing
  else changes, because the old code reads no review comment.
- The Owner can change the guide rules of the checklist and the reviewer model at the pull request review
  (`Conductor.Core.CodeReview.Checklist`, `config :conductor, Conductor.Adapters.Reviewer.ClaudeCode`).
