# A Label Is an Input, and Conductor Reads It by Its Full Scoped Name

## Context

The `Reversible` CheckStep (conductor#84) and the tool policy (conductor#72) read the Irreversible label "in any
case", because conductor has `Irreversible` and the org has `irreversible`. A second Check that reads a label, such as
the check list per type label of conductor#70, would meet the same clash. Gitea's scoped labels (`scope/name`) give a
Card one label of each exclusive scope. Conductor also puts labels of its own on a Card: `Building`, `Now: <state>` and
`Delay` (conductor#83).

## Decision

1. **A label is an input that a person sets.** Conductor reads a label only when a person sets it to tell Conductor
   something. The state of a Card and its alerts are events, not labels: card 182 (the Progress page) replaces the
   `Now: <state>` and `Delay` labels with Conductor's own data and `:telemetry` events, so card 216 leaves them as they
   are. The Owner, Sat 2026-12-05, 1:08 AM EST: "yes that makes sense. Less work and less code to maintain ourselves".
2. **Conductor reads an input label by its full scoped name only.** The one input label today is `change/irreversible`.
   The org and conductor both name it so, in the exclusive scope `change`, so the org label and the repo label read as
   one. Conductor matches no other case and no other scope. The Owner chose the scope names `change/` (and `now/`,
   `alert/` before the narrowing) in the Engineer's dialog of card 216.
3. **The TechLead renames the labels by API right after the deploy**, after it checks which harness tools read the
   org label `irreversible`. No Owner step.

## Consequences

- A new Check that reads a label reads a new scope, such as `type/`, and never mistakes one label for another.
- Between the deploy and the rename, Conductor reads no Irreversible label. No open conductor Card holds one at the
  deploy of card 216.
- `test/fixtures/gitea_labels.json` holds the label list of the org and conductor after the rename. A contract test
  checks that both name the label `change/irreversible`, in an exclusive scope.
- The Authorizer calls no module of Core, so the tool policy names the label itself. A test keeps the two names equal.
