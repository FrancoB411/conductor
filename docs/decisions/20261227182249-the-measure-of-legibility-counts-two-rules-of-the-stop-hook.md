# The Measure of Legibility Counts Two Rules of the Stop Hook

**Date:** Sun 2026-12-27

**Status:** accepted. The Owner asked for the measure and set its goal on 2026-12-19. The TechLead chose the design in
[card 596: Conductor counts the communication guide's rule breaks per 100 sentences of each day's replies, Cards and comments, instead of no measure of legibility](https://git.dendral.net/dendral/conductor/issues/596).

## Context

The Owner: "when you DON'T write that way, bugs happen more easily." The Stop hook refuses an unclear reply of the
TechLead, but it kept no count. No code read the sentences of a Card or a comment.

## Decision

1. **Conductor counts at each read, with the rules of the Stop hook.** `Conductor.Core.ReplyScan.legibility/1` counts
   the sentences and the breaks of `sentence-length` and `card-title`. The Stop hook calls the same two functions.
2. **The scenarios of a Card count as prose.** A fence marked `gherkin` is prose for the measure. Each other fence is
   code. The Stop hook still skips each fence.
3. **Only the writer mark names the writer.** All sessions write with one account. The Gitea Adapter keeps a text with
   the mark of the TechLead or of an Engineer at its start or its end. So a comment of Conductor counts nowhere, also
   when it quotes a mark.
4. **A text counts at the time that a session wrote it.** The Git host changes the edit time of a Card at each comment
   and move. With that time, one old Card would count again and again.
5. **The goal is under 2 breaks per 100 sentences.** The Owner set it. The Engineer set the line of far off goal at 4,
   two times the goal, as for "Owner messages per Card".

Rejected alternatives:

- **Save a count at each call of the Stop hook.** The hook reads the replies of the TechLead only, and the counts need a
  new store.
- **A readability grade, such as Flesch-Kincaid.** The grade does not know the rules of the communication guide.
- **An AI model reads each text.** Each pass would cost tokens, and one text could get two values.

## Consequences

- The Owner sees unclear writing on the day of the writing.
- A text can keep both rules and still be hard to read. Only a reader can judge the other rules.
- A text with no writer mark counts nowhere. The chat replies of an Engineer do not count.
- When a session edits an old Card, the new text counts on the day of the first writing.
- When Conductor cannot read the chat log of the TechLead, the measure is "not measured", because one writer is missing.
