# The Gitea Adapter Keeps the Ids of the Board for 10 Minutes

**Date:** Sun 2026-12-27

**Status:** accepted. The Owner approved the choice with
[card 123: Conductor finds the Board once and keeps its ids, instead of searching Gitea for it on each read](https://git.dendral.net/dendral/conductor/issues/123).

## Context

At each read of the Board, the Gitea Adapter searched the projects of the organization, and then read the columns of
the Board. Gitea gave the same answer each time. The server that runs Gitea is short of memory.

## Decision

1. **The Gitea Adapter keeps the ids of the Board and its columns for 10 minutes.** It never keeps the Cards of a
   column, so Conductor sees a move of the Owner at the next tick, as before.
2. **The Adapter checks the kept ids when an answer shows that they can be wrong.** Such an answer is a 404, a title
   that no kept column has, or a Card that no kept column holds. The Adapter then finds the Board again once, in the
   same call. The Card asked for this only after a 404. The Engineer added the other two answers: without them,
   Conductor takes a Card in a new column for a Card off the Board, and ends its Engineer.
3. **The ids live in `:persistent_term`.** They are no state of a Card, so the StateKeeper does not keep them.

Rejected alternatives:

- **The ids in the config.** A copy that a person writes goes stale, and each new repo needs one.
- **Fewer reads of the Board.** Conductor then sees a move of the Owner later.
- **An ETS table.** It needs a process that owns it, and the Adapter has none.
- **A store for each test.** The tests share one Board path and run at the same time. So config/test.exs keeps no ids,
  and only the tests of the kept ids turn them on.

## Consequences

- A pass of the Board Sensor sends one search for the Board in 10 minutes, not one for each read.
- When the Owner gives a column another title, Conductor can use the old title for up to 10 minutes.
- A read of a Card that is on no column sends as many requests as before.
