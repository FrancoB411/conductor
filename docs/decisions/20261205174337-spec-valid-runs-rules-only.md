# SpecValid Runs Plain Code Rules Only

**Status:** accepted. The Owner decided the scope on conductor#199 (Sat 2026-12-05: "build the rules"). The Engineer of
conductor#199 made the build choices below; the Owner checks them at the pull request review.

## Context

guides/architecture/validation-and-review.md, section 2, designed two validations of a Card spec before an Engineer
starts: syntactic rules, then a semantic check by the AI Coding Tool. Neither existed, and `DraftToBuild` ran only
`MovedIntoBuild`. The card-writing guide of dendral/guides lists eleven sections in its template, but most Cards of
Conductor hold six of them: of 67 Cards from number 120 on, 55 to 62 hold each of Now We Can, Why It Matters, Story,
Success Criteria, Implementation Plan and Out of Scope, and 15 to 19 hold Runs Repeatedly, What It Is, Audit or the
Closing Checklist.

## Decision

1. **Rules only.** `SpecValid` runs the plain code rules of `Conductor.Core.CardSpec`. Conductor runs no semantic check.
2. **Six required sections.** The rules require the six sections that Conductor's Cards hold, with What It Removes in
   place of Now We Can for a cleanup Card. We rejected the whole template: it would stop most Cards in Build.
3. **Gherkin reads the Story.** The Story's `gherkin` block must parse with Gherkin, the parser of Cabbage, so a Story
   that passes is a feature file that the feature tests read. Gherkin becomes a production dependency. We rejected a
   parser of our own: two parsers could disagree on a Story.
4. **The to-do list shows a failure as a Stop.** A Card held in Draft by `SpecValid` gets a `spec-invalid` Stop, with no
   time budget, whose text names the broken rules. We rejected a second kind of to-do item: the Stops are the one
   to-do list mechanism.
5. **A Check calls no module.** `Conductor.Core.Facts` puts the broken rules as the Card's `:spec` Fact with each Card
   Fact, and `SpecValid` reads that Fact (guides/architecture/boundary.md, rule 13).

## Consequences

- A Card in Build whose text breaks a rule gets no Engineer until the TechLead fixes the text.
- The saved row of a Card keeps no `:spec` Fact: a read computes it again, so a RollBack reads the row.
- A semantic check needs a new Card when the Owner asks for one.
