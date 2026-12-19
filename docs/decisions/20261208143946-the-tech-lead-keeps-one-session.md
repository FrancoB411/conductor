# The TechLead Keeps One Session Through Compaction

**Status:** accepted. The Owner decided that the TechLead keeps one session, and restarts only for a change of model
or tool, a stuck session, or the Owner's word, in
[card 362: The TechLead keeps one session through compaction and never restarts itself only because its context fills, so the Owner's chat is never archived](https://git.dendral.net/dendral/conductor/issues/362).

## Context

The TechLead's prompts told it to write a hand-off and send `restart_tech_lead` before its context ran out. It obeyed:
it restarted itself 12 times between Mon 2026-12-07 10:30 AM and Tue 2026-12-08 9:15 AM. Each restart ended the
session, and the Claude app archived the Owner's chat. Since conductor#81, the SessionStart hook gives each session its
task back after each compaction, so a restart no longer keeps anything that a compaction loses.

## Decision

1. **Claude Code compacts the TechLead's context; the TechLead does not restart.** After a compaction, the start text
   gives the TechLead its newest hand-off and the line that names `to_do`.
2. **The TechLead keeps its hand-off current at each decision**, so a compaction or a restart loses nothing.
3. **`restart_tech_lead` stays**, for a change of model or tool, a stuck session, or the Owner's word. Rejected: the
   removal of the tool, which would leave no way to swap the TechLead's model or tool.

## Consequences

- The Owner chats with one TechLead session for the whole day.
- A compaction summarizes the TechLead's context, so the TechLead relies on its hand-off and its live `to_do` for the
  detail that the summary drops.
- This record replaces the part of
  [Conductor starts the TechLead](20261206060450-conductor-starts-the-tech-lead.md) that says when the TechLead
  restarts.
