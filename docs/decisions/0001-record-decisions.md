# 0001: Record Decisions in docs/decisions/

**Date:** Sat 2026-11-28

## Context

No decision log existed. Decisions were spread over card comments and changelog notes.
A session could not look up a decision, and a new session did not know where to add one.

## Decision

The Owner decided, in the tech lead chat, that each repo keeps its decisions as Architecture Decision Records.
Each repo has one folder, `docs/decisions/`.
Each record is one Markdown file, `NNNN-short-title.md`, with the date, the context, the decision and its consequences.
`docs/decisions/README.md` explains the log, and `AGENTS.md` links it in the list of files to read first.
The app template got the log first (`dendral/app-template#25`). Conductor gets the same log (`dendral/conductor#6`), and harness gets it by `harness#592`.

## Consequences

- A session searches `docs/decisions/` before a design choice and finds earlier decisions.
- A session adds a record after a locked-file change, a design decision of a card, or an Owner decision.
- No check yet fails a PR that makes a decision with no record. `harness#592` adds that check for harness only.
