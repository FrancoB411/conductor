# The Owner Never Ends a Blocked Stop

**Date:** Tue 2026-12-22

**Status:** accepted. The TechLead filed
[card 695: Conductor alerts Franco only when Franco must act, instead of also when a Card waits on another Card, on a CI runner or on the TechLead's answer](https://git.dendral.net/dendral/conductor/issues/695).
This record replaces the last sentence of point 4 of
[Each Stop names the one Actor who ends it](20261221093040-each-stop-names-the-one-actor-who-ends-it.md). It also adds
to point 3 of that record: which comment is a question. The rest of that record stays.

## Context

The Owner got false alerts of blocked Cards. The Owner ended a `blocked` Stop when its blocker was in Draft or in no
column of the Board. But no act of the Owner on the blocked Card moves it: only the blocker can move.

An Engineer's question also stayed invisible on 2026-12-22. The Engineer wrote the mark `<!-- from=engineer -->` itself
before `Question:`, so its hook did not add the question mark. The Card then showed `conductor-error`.

## Decision

1. **The Owner never ends a `blocked` Stop.** The blocker ends it, also a blocker in Draft that waits on the Owner's
   move. The TechLead ends it when a blocker is in no column of the Board, as no Stop of such a blocker can start.
   - Rejected: a longer time budget for `blocked`. The alert comes later and is still false.
2. **The writer of the mark decides what a question is.** The Engineer's hook marks a comment as a question when its
   text starts with `Question:` after any HTML comments. The question mark takes the place of each mark that the
   Engineer wrote itself.
   - Rejected: the Stops read each comment again for `Question:`. Two places then decide what a question is.

## Consequences

- An email to the Owner always names an act of the Owner.
- A blocker in Draft is no Stop, so no Actor gets an alert of it. The text of the `blocked` Stop still says that the
  blocker waits on the Owner, and the TechLead's to-do list shows that Stop.
- The Performance measure of the Delays counts no `blocked` Stop, as it counts only the Delays that the Owner ends.
