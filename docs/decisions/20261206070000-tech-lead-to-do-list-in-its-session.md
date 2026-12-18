# Conductor Types the TechLead's To-do List Into Its Session, and Its Turn Reads It

**Status:** accepted. The Owner decided on Sat 2026-12-05, with the TechLead, that Conductor types the TechLead's
whole to-do list into the TechLead's session at each change, as it tells an Engineer, that the list has a fingerprint,
and that the TechLead's turn of the list acknowledges it, in
[card 275: The TechLead's to-do list is typed into the TechLead's session on each change, and its reading is recorded](https://git.dendral.net/dendral/conductor/issues/275).
The Engineer of that Card chose items 2 to 4, against the alternatives below. The Owner checks them at the pull
request review.

## Context

On Sat 2026-12-05 three Cards stood still for 1.5 to 3.5 hours. Conductor saved a Delay for each, but the TechLead's
to-do list existed only as a Query, and no code and no step of the TechLead's start read it. Each Delay said "The
Owner must act", also when the TechLead could act.

## Decision

1. **The list goes into the TechLead's session.** The Command `TellTechLead` types the whole list, one line, with
   `priv/prompts/tech_lead/to_do.md`, through the AI Session Adapter's `tell/2`. The fingerprint is the hash of the key
   of each item (Card, Cause, start), so the same list has the same fingerprint after a restart, and no counter is
   stored.
2. **The StateKeeper hands a list on only between turns.** At a Clock Fact, the list goes on when it changed, the
   TechLead's state line shows `Stop`, and no typed list waits for its read. So a list that changes during a turn goes
   once, as its newest form. Rejected: a job for each change that snoozes until the turn ends, which types each old
   form after the turn.
3. **A list is typed when the Action log says so.** The run of `tell_tech_lead` that ended `done` marks its list typed,
   and only then does a bare `Stop` (decision 4) read it. The `UserPromptSubmit` that names the fingerprint of the list
   handed on reads it with no mark, so a list typed before a restart, whose job ObanUniqueJob drops after it, still
   counts as read. Rejected: a mark at the hand-on, which would take the `Stop` of a turn before the typing as a read.
4. **A `Stop` after the typing reads the list too.** The Engineers Sensor reads the state line once each Poller pass
   (10 seconds), so a turn shorter than a pass shows only its `Stop`. Conductor typed the list between turns, so the
   next `Stop` ends the turn of that list. The `UserPromptSubmit` that names the fingerprint counts when the Sensor sees
   it. Rejected: the `UserPromptSubmit` alone, which misses each short turn and alerts the Owner for a list the
   TechLead read.
5. **The 10 minutes start when a Wait joins the TechLead's list.** Rejected: start them when Conductor types the list.
   A TechLead session that is gone, a turn that never ends, or a job that ObanUniqueJob drops after a restart types
   nothing, so no Wait would ever alert the Owner. A Wait that joins during a long turn of the TechLead alerts the
   Owner too: the TechLead did not see it.

## Consequences

- A Wait reaches the TechLead within one Poller pass of the end of its turn.
- The Action log of the key `tech-lead` holds each typed list and each read, with its fingerprint and time.
- A Wait that no read list holds 10 minutes after it joined the TechLead's list reaches the Owner as
  `not-acknowledged`, with one Delay comment. This also catches a TechLead session that is gone or stuck in a turn.
- The memory of the reads is in memory only. At a restart Conductor reads back the last list read from the Action log:
  when the list is still that list, its Waits count as seen. Each other Wait waits for a read again from the restart,
  and a read of a list typed before the restart still counts.
- Each Delay comment names who must act: the Owner, or the TechLead, or Conductor has a bug.
