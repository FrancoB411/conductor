# CI Refuses a Guide or a Prompt in Which Data Acts

**Date:** Sat 2026-12-26

**Status:** accepted. The Owner approved the choice with
[card 787: CI refuses a guide or a prompt in which data acts, instead of one more rewrite of the guides by hand](https://git.dendral.net/dendral/conductor/issues/787).

## Context

Each AI session reads the guides and the prompts at its start, and copies their language. Engineers rewrote the guides
by hand more than once, so that code and people act and data does not. No code checked the next change, so later
sessions brought the old wording back.

## Decision

1. **The word check of CI also refuses data that acts.** It reads `guides/`, `AGENTS.md` and `priv/prompts/`. When it
   finds a place, CI is red, and the log names the file, the line and the words.
2. **The check uses the function of the Stop hook,** `Conductor.Core.DataActs.find/1`. So one pair of word lists applies
   to the replies and to the guides.

Rejected alternative:

- **The code review judges the wording.** A review reads only the new lines, and two reviews can give two answers.

## Consequences

- The check misses each word that is not on the two lists, and a place that a line break splits.
- Some hits are wrong, such as "The list leaves out" or "Which Card gets". The Engineer writes the sentence in another
  way.
- A new word on the lists also applies to the guides. The Engineer who adds it writes the lines that it finds again.
