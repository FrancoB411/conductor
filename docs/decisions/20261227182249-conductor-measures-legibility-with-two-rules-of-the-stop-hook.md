# Conductor Measures Legibility With Two Rules of the Stop Hook

**Date:** Sun 2026-12-27

**Status:** accepted. The Owner asked for the measure and set its goal on 2026-12-19. The TechLead chose the design in
[card 596: Conductor counts the communication guide's rule breaks per 100 sentences of each day's replies, Cards and comments, instead of no measure of legibility](https://git.dendral.net/dendral/conductor/issues/596).

## Context

The Owner: "when you DON'T write that way, bugs happen more easily." The Stop hook refuses an unclear reply of the
TechLead, but it kept no count. No code read the sentences of a Card or a comment.

## Decision

1. **Conductor counts at each read, with the rules of the Stop hook.** `Conductor.Core.ReplyScan.legibility/1` counts
   the sentences and the breaks of `sentence-length` and `card-title`. The Stop hook calls the same two functions.
2. **Conductor counts the scenarios of a Card as prose.** For the measure, Conductor reads a fence marked `gherkin` as
   prose, and each other fence as code. The Stop hook still skips each fence.
3. **Conductor knows the writer by the writer mark only.** All sessions write with one account. The Gitea Adapter keeps
   a text with the mark of the TechLead or of an Engineer at its start or its end. So Conductor counts none of its own
   comments, also when Conductor quotes a mark in one.
4. **Conductor counts a text at the time that a session wrote it.** The Git host changes the edit time of a Card at each
   comment and move. With that time, Conductor would count one old Card again and again.
5. **The goal is under 2 breaks per 100 sentences.** The Owner set it. The Engineer set the line of far off goal at 4,
   two times the goal, as for "Owner messages per Card".

Rejected alternatives:

- **Save a count at each call of the Stop hook.** The hook reads the replies of the TechLead only, and Conductor
  would need a new store for the counts.
- **A readability grade, such as Flesch-Kincaid.** The formula contains no rule of the communication guide.
- **An AI model reads each text.** Conductor would spend tokens at each pass, and the model could give one text two
  values.

## Consequences

- The Owner sees unclear writing on the day of the writing.
- A writer can keep both rules and still write a text that is hard to read. Only a reader can judge the other rules.
- Conductor counts no text without a writer mark, and no chat reply of an Engineer.
- When a session edits an old Card, Conductor counts the new text on the day of the first writing.
- When Conductor cannot read the chat log of the TechLead, the measure is "not measured", because Conductor
  cannot count one of the writers.
