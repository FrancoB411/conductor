# A Rated Guide Rule Never Blocks a Card

## Context

Each guide section with a `(checked by review: ...)` line gives a RULE row of the code review, and each RULE row can
block a Card. On 2026-12-20 many Cards needed an extra review round only for
`RULE communication-style-guide.md#use-simplified-technical-english`. Each round cost a Fresh Start of the Engineer, a
full PR QA run and a new review ([conductor#643](https://git.dendral.net/dendral/conductor/issues/643)).

## Decision

The Owner decided: the code review rates such a rule and records each miss, and the rule never blocks a Card.

- **A. Pick: a guide mark per section.** A section with a `(rated by review: ...)` line gives a RULE row, as a
  checked section does. The Reviewer answers it as before. Its Fail shows as `Rated` and never blocks. The marker of
  the review comment records it in `rated=<keys>`. The guide is the one home of the level of each rule.

Rejected:

- **B. A list of rated row keys in `config/`.** It makes a second home of the level of a rule.
- **C. A text check before CI.** The Owner rejected it.
- **D. No CI run for a change of prose only.** The Owner rejected it.

## Consequences

- A rated miss costs no review round, no CI run and no Fresh Start.
- Each checked rule still blocks, as before.
- A reader counts the misses of each rule from the `rated=` field of the review comments, with no new table.
- A review comment written before this decision has no `rated=` field, and Conductor reads it as no rated miss.
- Which sections take the rated mark is a guide change: card guides#40.
