# Conductor Finds Data That Acts in a Reply With Two Word Lists

**Date:** Sat 2026-12-26

**Status:** accepted. The Owner approved the choice with
[card 786: Conductor refuses a TechLead reply in which data acts, such as "the Card waits", instead of Franco correcting each new TechLead](https://git.dendral.net/dendral/conductor/issues/786).

## Context

Code and people act. Data contains, is or has. When the Owner reads "the Card waits", they cannot see who really waits,
and so they can miss a bug. The TechLead had this rule in a note since 2026-12-19, and broke it again on 2026-12-26. The
Owner explained the rule to each new TechLead.

## Decision

1. **The Stop hook refuses a TechLead reply in which data acts.** `Conductor.Core.DataActs` looks for a word for data
   right before an action, with two word lists. The Owner can read both lists.
2. **The TechLead keeps a word on a list only while at least 9 of 10 of its hits are right.** The Engineer read each hit
   in 278,000 words of guides, records and commit messages. For "runs", 5 of 8 hits were wrong, as in "after 1,000 Card
   runs". So the TechLead took "runs" off the list. In the last 200 replies of the TechLead, 13 of 14 hits were right.
3. **The module reads table rows too,** because the Owner reads them. It skips code, quoted text and links.

Rejected alternatives:

- **An AI model judges each sentence.** Conductor would call the model for each reply, and pay for it in time and tokens.
  The model could also give two different answers for the same reply. An Engineer can add a model later, for the
  sentences that the module misses.
- **The Owner only improves the text of the guides.** The Owner had the guides rewritten more than once, and each new
  TechLead broke the rule again.

## Consequences

- The TechLead corrects the sentence in the same turn, and the Owner does not explain the rule again.
- The module misses each word that is not on the two lists.
- Some hits are wrong, such as "The module that reads the file gets a new name". After a wrong hit, the TechLead writes
  the reply again once, because the hook refuses a reply once per turn.
- Conductor counts the refusals. From the count, the Owner sees whether the TechLead learns the rule.
