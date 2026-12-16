# A Change of the Decision Core Comes With Its Law

**Status:** accepted. The Owner asked for the rule on 2026-12-15: "Should that be a rule? Otherwise we might miss rules
and have incomplete test coverage." The TechLead filed conductor#474. The Engineer of conductor#474 made the choices
below; the Owner checks them at the pull request review.

## Context

Changed-line coverage proves that a changed line ran. It does not prove that a rule holds for every Card state. On
2026-12-15, three faults passed coverage and broke a rule that a law states: a Check that waits posted red
(conductor#470), a starting Engineer gave `no-reason` (conductor#472), and a run again ran no fix (conductor#473). No
guide asked a change of the CommandPicker, the Stops or a lifecycle Check for a law, so the laws of `test/laws/` came
Card by Card.

## Decision

1. **The decision core is a list of paths.** `scripts/decision-core.txt` holds the CommandPicker, the Stops, the walk
   of the Lifecycle and the folder of its Checks. The guide and the gate cite that one file. The UI and the Adapters
   are not in the core: they keep changed-line coverage and their integration tests.
2. **The walk of the Lifecycle is in the core.** The Card names the Checks. The rule that the Card keeps, "Each Check
   stops a Card until it passes", lives in the walk (`lib/conductor/core/lifecycle.ex`), so a change of the walk needs
   a law too.
3. **A gate reads the diff, not the laws.** `scripts/core-change-has-law.exs` fails when the diff changes a core path
   and no file of `test/laws/`. The job `laws` runs it first, with the base of its step "Code changed?", before Nix and
   Lean. `mix precommit` runs it with `origin/master`, as it runs the changed-line gate.
4. **The pull request text names the core code that has no Lean proof.** The gate cannot tell what Lynx translates.
   The code review reads the pull request text.

Rejected alternatives:

- **A gate that maps each core file to its own law file.** Only the CommandPicker has a law file today. Such a map
  makes each new law a change of the gate too.
- **A gate that checks the law for each changed function.** It needs a parse of Elixir and of Lean, for a rule that
  the code review keeps with one read of the diff.

## Consequences

- A pull request that changes a core file and no law fails `PR QA / laws`, and the failure names each core file.
- Any change of a file of `test/laws/` satisfies the gate. The code review checks that the law keeps the changed rule.
- A rename of a core file fails `test/conductor/core_change_has_law_test.exs` until the list follows it.
