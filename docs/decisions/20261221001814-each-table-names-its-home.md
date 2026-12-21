# Each Table Names the Home of Its Data

**Date:** Sat 2026-12-19

**Status:** accepted. The Owner answered the open question of
[card 591: The module of each table names the home of its data beside its bound, instead of no rule that says which copy is the source](https://git.dendral.net/dendral/conductor/issues/591).

## Context

[Gitea, then the job queue](20261220230244-state-from-gitea-and-the-job-queue.md) decided the order of the sources of
state. The guide said only that the StateKeeper stores no copy of a Card's Stage. Twelve tables existed, and none said
where its data truly lives. So a reader could not tell a second source from a needed record.

## Decision

1. **Each table names its home.** The module of each table has a `**Home:**` paragraph beside its `**Bound:**` and
   its `**Remover:**`. The store test fails a table with no home.
2. **The homes.** A home is Gitea, the job queue, memory rebuilt at start, or Conductor's own record.
3. **Conductor's own record.** Conductor's SQLite database holds Conductor's jobs and its own history of events, such as
   the ended Stops. It also holds the contracts between the Owner and Conductor: the grants and the Settings. It never
   holds a copy of what a Card holds. The Owner: "It holds the history that doesn't belong in the cards."
4. **A table that waits for its deletion names its source and the Card that deletes it.** The Owner gave each table
   its home:

| Table | Home |
| :--- | :--- |
| `card_states` | Gitea. [card 546](https://git.dendral.net/dendral/conductor/issues/546) deletes the table. |
| `measures` | None: Conductor computes each period on read, as for today since [card 581](https://git.dendral.net/dendral/conductor/issues/581). [card 636](https://git.dendral.net/dendral/conductor/issues/636) deletes the table. |
| `stops` | Memory rebuilt at start for each open Stop. Conductor's own record for each ended Stop. |
| `actions` | The job queue: Oban holds each done job 30 days with its Reason. [card 636](https://git.dendral.net/dendral/conductor/issues/636) deletes the table. |
| `session_states` | Memory rebuilt at start: unknown until the next hook or `Engineers` Fact. [card 636](https://git.dendral.net/dendral/conductor/issues/636) deletes the table. |
| `session_ends` | None: no code reads it since [card 581](https://git.dendral.net/dendral/conductor/issues/581). [card 636](https://git.dendral.net/dendral/conductor/issues/636) deletes the table. |
| `review_scores` | Gitea: the weekly pass reads each Score row from the review comments. [card 636](https://git.dendral.net/dendral/conductor/issues/636) deletes the table. |
| `refactor_lists` | Memory rebuilt at start: the weekly pass computes it again from Gitea. |
| `settings` | Conductor's own record: the Owner's word has no other home. |
| `grants` | Conductor's own record: the Owner's word has no other home. |
| `grant_uses` | None: nothing reads it. [card 636](https://git.dendral.net/dendral/conductor/issues/636) deletes the table. |
| `oban_jobs` | The job queue. |

5. **One exception to the timestamp names.** The record `0020-tell-engineer-on-red-ci.md` takes the UTC time of its
   first commit, `20261202000610`. Then the number 0020 names one record only. The Owner allowed this one exception
   to [Timestamp names](20261204143036-timestamp-decision-names.md).

## Alternatives

- **A list of all tables in the guide, checked by a test that compares it with the database.** Rejected: a second
  list of the tables, and a test that keeps two lists equal.
- **A guide rule only, checked by review.** Rejected: a new table merges unseen when the reviewer misses it.

## Consequences

- A new table names its home before it merges.
- [card 636: Conductor reads measures, the Action log, session states and ends, review scores and grant uses from their homes, and migrations drop their six tables, instead of six copies in SQLite](https://git.dendral.net/dendral/conductor/issues/636)
  deletes the six tables that the Owner gave "delete".
- [card 546: A migration drops the card_states table from Conductor's database, instead of keeping a copy of the Card Facts that no code reads](https://git.dendral.net/dendral/conductor/issues/546)
  deletes `card_states`.
- Since [card 581: The StateKeeper computes today's six Performance measures by the hour at each read, instead of nine measures saved after each day and week ends](https://git.dendral.net/dendral/conductor/issues/581),
  Conductor computes today's measures on read, and no code reads `session_ends`.
