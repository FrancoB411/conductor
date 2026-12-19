# The Milestone of the GitHost Is the Epic, and Conductor Closes the Milestone

**Status:** accepted. The Owner chose it on Wed 2026-12-09, in
[card 425: The milestone of the GitHost is the Epic, so the Owner groups Cards in a milestone and Conductor closes the milestone when its Epic test passes](https://git.dendral.net/dendral/conductor/issues/425):
"we don't have to keep track of the checkboxes on the epic card. the cards are the checkboxes." It replaces items 1, 2
and 4 of [A Card names its Epic on a line](20261205234854-a-card-names-its-epic-on-a-line.md). Item 3 stays: the
merged commit is the newest commit of the pull request.

## Context

The Epic was a Card with a `### Epic` section, and each Card of the Epic named it on an `Epic:` line. So the TechLead
kept one list of the Epic's Cards twice: the `Epic:` lines and the Epic Card. The two lists drift apart. The GitHost
already groups Cards in milestones and counts the open and closed Cards of each (conductor#302), and GitHub has
milestones too: a milestone has a description, a state, a count of open and closed issues, and a page.

## Decision

1. **A milestone whose description holds a `gherkin` block is an Epic, and each Card in it is a Card of the Epic.**
   No Card names its Epic in its text, and no Epic Card exists. A milestone with no `gherkin` block is a plain
   milestone. Conductor names the Epic `<repo>#m<id>`.
2. **The Epic test is two files named after the milestone, in the repo of the Card:**
   `test/features/epic-<repo>-m<id>.feature` and `test/features/epic_<repo>_m<id>_test.exs`. The `:gap` rule stays.
3. **The Commands read the Feature from the Card's milestone.** StartEngineer, FreshStart, RestartEngineer and
   NotifyEngineer read the milestone through the GitHost Adapter. The GitHost behaviour gives the milestone's id,
   description, state and page address, gives a Card's milestone id, and closes a milestone.
4. **CloseEpic writes its one comment on the merged Card, then closes the milestone.** A milestone has no comments.

Rejected: keep the Epic Card and read its Cards from the milestone. The Epic Card would hold the same goal as the
milestone, so the two would drift apart again.

## Consequences

- A Card in a milestone costs the GitHost Sensor one read of the milestone at each pass, also for a plain milestone,
  and, for an Epic, two file reads once its pull request has a commit. A Card in no milestone costs nothing.
- A Card is in one milestone or none, so a Card is in one Epic or none.
- The dependency graph can show an Epic's progress from the milestone's own count.
