# The Merge Gate Has Proofs: Lean for the Picker, StreamData for the Walk, and pick/2 Loses merge?

## Context

The audit of master `ff42e4f5` (conductor#408) found three gaps on the path to the merge, the one Command that cannot
be undone:

- Law 1 of the CommandPicker proved `pick(event, merge?: false)`, a path that production never takes: both callers
  passed `merge?: true`. `merge?` was the off switch of the merge before [ADR 0024](0024-two-owner-approvals.md) turned
  the merge on. Since then it was an argument for the tests only, which [ADR 0019](0019-unused-code-fails-the-build.md)
  item 4 forbids.
- The walk that names the merge (`Conductor.Core.Lifecycle.walk/3`) had no law at all.
- `CommitMatches` passed an open pull request with no `ci_commit`, and `RequiredChecksReported` passed a Card with no
  `:required_checks` Fact. So an old saved row could let the CI result of an older commit count for the newest.

The Owner set the rule for the proofs: "lean for the functional core and stream for the other stuff". A Lean proof of
`walk/3` would need about 850 lines rewritten into the subset that Lynx translates: the Lifecycle, CheckTemplate, the
Fingerprinter and 17 Checks.

## Decision

This record amends item 1 of [ADR 0023](0023-commandpicker-laws-with-lynx.md) and item 5 of
[ADR 0024](0024-two-owner-approvals.md). The rest of both records stays.

1. **The Owner's rule for proofs.** Lean proves a safety law of `Conductor.Core` when the code decides a Command that
   acts outside Conductor and Lynx translates it with no rewrite. StreamData checks every other law, and checks that
   code outside the subset agrees with the proven function.
2. **`pick/2` becomes `pick/1`.** No caller turns the merge off. A future kill switch of the merge is a config
   setting, not an argument (ADR 0019 item 4). This replaces ADR 0024 item 5, "`pick/2` and its laws do not change".
3. **Law 1 states the path that production runs.** The CommandPicker gives the merge if and only if the Stage is
   `review`, the fix is `merge_pull_request` and the fingerprint is a binary, and the merge names the Event's Card,
   fingerprint and head (docs/laws/core.md, Law 2.2.3). It replaces "no merge without the caller's permission" in
   ADR 0023 item 1. Lean proves it. Law 2 loses its `merge` input.
4. **A property states the merge gate over raw Facts.** `test/conductor/core/merge_gate_test.exs` checks, for any
   Facts and any earlier walks, that the walk names the merge only for a Card in Review that the Owner moved into
   Build, with no Irreversible label, an open pull request, green CI, every required check and a passed code review
   on the head, and no open blocker. The spec is a list written by hand: it reads no Check, so a deleted Check fails
   it.
5. **A Check that cannot read its Fact fails.** `CommitMatches` and `RequiredChecksReported` fail an open pull
   request whose Fact is missing.

## Alternatives

- **Keep `merge?` and prove the `true` side too.** Rejected: an argument for the tests only, and a law of a path that
  production never takes.
- **Read the spec of the gate from `ReviewToDone.checks/0`.** Rejected: the property is then a restatement of the
  walk, and a deleted Check passes unseen.
- **A Lean proof of `walk/3`.** Rejected for now: about 850 lines rewritten into the Lynx subset.

## Consequences

- A change that lets the walk name the merge without one condition of the gate fails `mix test`, and names the
  condition.
- A Card whose saved row lacks `ci_commit` or `:required_checks` waits in Build until the next read of the GitHost
  Sensor, which gives both for each open pull request.
- The generators of `test/support/core_generators.ex` give the Facts of every Stage, so the other Lifecycle laws
  (conductor#411) reuse them.
