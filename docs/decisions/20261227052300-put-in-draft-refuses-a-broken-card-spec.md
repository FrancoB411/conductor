# put_in_draft Refuses a Card Whose Text Breaks the Card Spec

**Date:** Sun 2026-12-27

**Status:** accepted. The TechLead named the options and the pick in
[card 433: Conductor refuses to put a Card in Draft when its text breaks a rule, instead of stopping it after the Owner starts it](https://git.dendral.net/dendral/conductor/issues/433),
and the Owner moved the Card into Build. It extends
[SpecValid Runs Plain Code Rules Only](20261205174337-spec-valid-runs-rules-only.md).

## Context

`put_in_draft` read no text of a Card. `SpecValid` found a broken rule only after the Owner moved the Card into Build.
So the Owner read and started a Card that could not run.

## Decision

1. **`put_in_draft` refuses the Card.** It runs `Conductor.Core.CardSpec.problems/1`, the same rules as `SpecValid`.
   It keeps a Card that breaks a rule off the Board, and the Action log names each broken rule.
2. **The Command reads the text from the Git host.** Rule 4 of [Boundary](../../guides/architecture/boundary.md#the-rules)
   lets only a Sensor read the OutsideWorld, and this read is an exception. Conductor can have no Fact, or an old Fact,
   of a Card on no board. The TechLead also sends the Command right after an edit of the text.
3. **The rules apply to each Card of every repo**, as `SpecValid` does.
4. **A result in the Action log has a reason of up to 400 characters.** It was 120. A Card with every section missing
   gives 263 characters.

## Alternatives

- **Put the Card in Draft and give a warning.** Rejected: the Owner can still start the Card.
- **Read the text from the Facts.** Rejected: the Command could judge an old text, or find none.

## Consequences

- `SpecValid` stays: the TechLead can break a rule with a later edit of the text.
- `put_in_draft` does not check the Epic of the Card. `SpecValid` still finds a broken Feature of an Epic after the
  move into Build.
- Each `put_in_draft` makes one more read of the Git host.
- The Action log cuts a reason of more than 400 characters. The TechLead then fixes the named rules and sends the
  Command again to read the rest.
