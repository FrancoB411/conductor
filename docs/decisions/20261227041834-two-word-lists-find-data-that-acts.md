# Two Word Lists Find Data That Acts in a Reply

**Date:** Sat 2026-12-26

**Status:** accepted. The Owner approved the choice with
[card 786: Conductor refuses a TechLead reply in which data acts, such as "the Card waits", instead of Franco correcting each new TechLead](https://git.dendral.net/dendral/conductor/issues/786).

## Context

Code and people act. Data contains, is or has. A sentence such as "the Card waits" hides who really waits, and so it can
hide a bug. The TechLead had this rule in a note since 2026-12-19, and broke it again on 2026-12-26. The Owner explained
the rule to each new TechLead.

## Decision

1. **The Stop hook refuses a TechLead reply in which data acts.** `Conductor.Core.DataActs` looks for a word for data
   right before an action, with two word lists. The Owner can read both lists.
2. **A word stays on a list only while at least 9 of 10 of its hits are right.** The Engineer read each hit in 278,000
   words of guides, records and commit messages. For "runs", 5 of 8 hits were wrong, as in "after 1,000 Card runs".
   So the TechLead took "runs" off the list. In the last 200 replies of the TechLead, 13 of 14 hits were right.
3. **The module reads table rows too,** because the Owner reads them. It skips code, quoted text and links.

Rejected alternatives:

- **An AI model judges each sentence.** Each reply then needs a model call, which costs time and tokens. The same reply
  can also get two different answers. A later Card can add a model for the sentences that the lists miss.
- **Only a better text in the guides.** The Owner had the guides rewritten more than once, and each new TechLead broke
  the rule again.

## Consequences

- The TechLead corrects the sentence in the same turn, and the Owner does not explain the rule again.
- The module misses each word that is not on the two lists.
- Some hits are wrong, such as "The module that reads the file gets a new name". A wrong hit costs one rewrite, because
  the hook refuses a reply once per turn.
- The count of the refusals shows whether the TechLead learns the rule.
