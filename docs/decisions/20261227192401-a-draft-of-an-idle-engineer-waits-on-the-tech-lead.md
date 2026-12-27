# A Draft of an Idle Engineer Waits on the TechLead

**Date:** Sun 2026-12-27

**Status:** accepted. The TechLead named the options and the pick in
[card 794: Conductor names the TechLead when a draft pull request waits, instead of a false error of its own](https://git.dendral.net/dendral/conductor/issues/794),
and the Owner moved the Card into Build. The Engineer added point 2 from the audit that the Card asks for.

## Context

A Check that `Known.waits_on/2` did not name gave `no-reason`, and `conductor-error` after the acting budget. So a Card
with a draft pull request and an idle Engineer said "Conductor has a bug". But no Command of Conductor ends a draft:
only the Engineer removes `WIP:`.

The Engineer listed each Check of `BuildToReview` and `ReviewToDone` that gave `no-reason`. No Command removes a
shortcut tag that the Card fixes either.

## Decision

1. **A draft pull request (`NotDraft`) of an idle Engineer gives `tech-lead-decision`.** The TechLead tells the Engineer
   to go on. The text of the Stop names the pull request and the act of the Engineer.
2. **A shortcut tag that stays (`NoShortcuts` with Fail) gives the same Cause**, for the same reason.
3. **The state of the Engineer comes first.** A Card whose Engineer works has no Stop. A Card with no Engineer waits on
   Conductor, which starts one.
4. **A law names what ends each other Check that gives `no-reason`.** A new Check fails the law until it has a Cause or
   a line in the law.

Rejected alternatives:

- **A new Cause for a planned wait on an Owner step.**
  [Card 430](https://git.dendral.net/dendral/conductor/issues/430) owns the Owner steps.
- **The Engineer leaves a question open until the step is done.** This hides the gap, and the next Engineer falls into
  it again.

## Consequences

- A draft or a shortcut tag no longer gives a false `conductor-error`.
- An Engineer that pauses on purpose puts its Card on the TechLead's to-do list at the end of its turn.
- `CommitMatches` keeps `conductor-error`: Conductor's own GitHost Sensor ends that wait, so a long wait is a real error.
