# The Locked-Files Rule Is the One Rule for AGENTS.md

## Context

conductor#72 added the tool policy (ADR 0020) with a deny rule `:edit_agents_md`. It refused every edit of
`AGENTS.md` by the TechLead and every Engineer, in every repo, because Conductor's own `AGENTS.md` holds links only.
The locked-files rule (ADR 0024, ADR 0037) already decides who changes `AGENTS.md`: a Card changes it only when the
Card names it at the Owner's move into Build.

Card Concept-Garden#37 had one deliverable, a section of `AGENTS.md`. The Owner approved it by the move into Build,
so the locked-files rule allowed it. The tool rule still refused the edit, and the Engineer waited about 3 hours
(conductor#173). Two rules decided the same question, and the tool rule did not read the Owner's approval.

## Decision

The Owner decided (conductor#173, Fri 2026-12-04): remove the tool rule `:edit_agents_md`, its deny lines in the
settings of each session, and its grant words. The locked-files rule is the one rule for `AGENTS.md`. This amends
ADR 0020: the tool policy has five deny rules.

## Consequences

- An Engineer edits the `AGENTS.md` of its repo when its Card names that file. A Card that does not name it still
  fails the locked-files check, as before.
- "AGENTS.md holds links only" stays a guideline of Conductor's own repo. `test/decision_log_test.exs` checks it for
  this repo; no tool rule checks it for other repos.
- No Owner's grant names `AGENTS.md` any more.
