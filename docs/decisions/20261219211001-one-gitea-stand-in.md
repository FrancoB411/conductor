# The Tests Teach Each Gitea Rule to the Gitea Twin Only

**Date:** Sat 2026-12-19

**Status:** accepted. The Owner's rule, through the TechLead, in
[card 607: The tests teach each Gitea rule to the Gitea twin only, and CI refuses a new rule in the old test GitHost](https://git.dendral.net/dendral/conductor/issues/607).
It replaces item 9 of [0022](0022-gitea-twin.md).

## Context

Item 9 of record 0022 kept the old test GitHost, `test/support/adapters/git_host/fake.ex`, and said: "A later Card
moves them to the twin and deletes it." No Card did. So both stand-ins of Gitea kept growing. The test-churn audit of
2026-12-19 read 192 merged pull requests of 14 days. The two stand-ins took 74 edits from Cards that did not own them,
and `fake.ex` alone took 23. Two Cards taught the same Gitea rule to both stand-ins. The Owner: Engineers keep editing
tests that their Card does not touch, "and this is how you get bugs".

## Decision

1. **The old test GitHost takes no new rule.** A pull request may delete lines of `fake.ex`, and may add none. The CI
   step "The old test GitHost takes no new rule" of the job `checks` and one line of `mix precommit` run one shell
   line. The shell line fails on an added line, and names the Gitea twin as the place for the rule.
2. **Five Cards move the tests to the twin, one group each.** Card 607 moves the tests of `test/conductor/adapters/`.
   Then one Card each moves `test/conductor/inputs/`, `test/conductor/commands/`, and `test/conductor/runtime/` with
   `test/conductor_web/` and the support files. The last Card moves `test/features/`. It deletes `fake.ex`, its line
   of `config/test.exs`, `merged_pull_contract_test.exs` and the check, and points the test config at the twin.
3. **`merged_pull_contract_test.exs` stays until the last Card.** It keeps the old test GitHost equal to the Gitea
   Adapter over the twin while other tests still use it.

Rejected: one Card that moves all 112 files and deletes `fake.ex`. It is about 3,000 lines in one review, and it
collides with each Card in Build that adds a test.

Rejected: five Cards with no check. Cards in Build would keep adding rules to `fake.ex` while the move runs, as after
record 0022.

Rejected: a check that fails each new test line that names the old test GitHost. Each Card in Build adds a feature
test, often with the old test GitHost, so the check would stop Cards mid-build. A new rule drives the cost, not a new
call of an old rule.

Rejected: a contract test that keeps the two stand-ins equal. Each rule still needs two edits.

## Consequences

- A Card that needs a new Gitea behavior in a test teaches it to the Gitea twin, and points its test at the twin with
  `BoardActions.use_git_host/1`.
- A Card may still call an old rule of `fake.ex` from a new test, until the last Card of the move.
- A deletion in `fake.ex` must be a pure deletion: a changed line counts as an added line.
