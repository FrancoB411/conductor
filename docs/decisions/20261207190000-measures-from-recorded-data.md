# The Performance Measures Come From Recorded Data

**Status:** accepted. The TechLead wrote the design in the Implementation Plan of
[card 94: The TechLead reads the Punch list of Stops through the API, and Conductor sets the merge time budget from its own merge history](https://git.dendral.net/dendral/conductor/issues/94)
(2026-12-06). The Engineer of card 94 decided the details below while it built the Card (2026-12-07). It builds item 6
of [0026](0026-record-stops-before-checks.md).

## Context

The Owner approved six Performance measures on 2026-12-04, and three counts of the Owner's own work on 2026-12-05. No
person types a value, so each measure must come from data that Conductor records. The merge budget was a fixed 10
minutes, and its green time lived in memory, so a restart started it again.

## Decision

1. **The merge history is a table.** At each Clock Fact the StateKeeper writes, for each Card, the time it first sees
   the Card in Build or Review, the time its CI turns green in Review, and the time of its merge (`merge_times`). The
   merge budget, the lead time and the deploy frequency read it.
2. **The periods are UTC days and ISO weeks in UTC**, as the refactor list counts weeks. Conductor has no time zone
   database, and the Owner's "after midnight Eastern" would need one. A Poller reads every 10 minutes, and saves a
   period once, at the first read after its end.
3. **The Git host tells who acted.** The `project_board` items of a Card's timeline name the login of each move, and the
   merged pull request names the login that merged it. The Owner's Gitea login comes from config (`GITEA_OWNER`, else
   `CONDUCTOR_OWNER`).
4. **A revert or a fix follows a merge** when a later merge has a title that starts with `Revert` or `Fix` and names
   the merged Card. **A failed Deploy belongs to the newest merge:** the Deploy that follows a merge deploys it.
5. **The Owner's messages come from the TechLead's transcripts**, only the entries that a person typed: no tool result,
   no meta entry, no subagent line, no slash command and no prompt with a `from=` marker.

## Alternatives

- **The move into Build from the Git host's timeline.** Rejected: a `project_board` item does not name its column.
- **Eastern days with a fixed offset of 5 hours.** Rejected: it is wrong half of the year.
- **The merge commit of each merge, to match a failed Deploy.** Not now: the `PullRequest` Fact holds the head of the
  pull request, not the merge commit.

## Consequences

- A restart keeps the green time of each pull request, so a `merge-not-run` Stop starts at the right time.
- The first 20 merges after the deploy use the 10-minute budget.
- A day boundary falls at 7 PM Eastern in winter. The weekly numbers match the refactor list's weeks.
- A revert whose title names no Card does not count as a failure.
