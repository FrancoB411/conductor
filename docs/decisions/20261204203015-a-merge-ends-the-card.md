# A Merged Pull Request Ends the Card

## Context

On Fri 2026-12-04 three Cards stayed on the Board after the Owner merged their pull requests by hand (conductor#171).
The walk saw a merge only at the last CheckStep of `ReviewToDone`, `PullRequestMerged`, and each CheckStep before it
had to pass first. Conductor's own merge meets them. A person's merge may not: alton-atland-site#6 merged in Build with
no CI result, and conductor#118 merged in Review with red CI. The Card then stayed in its column, and the Engineer of
conductor#118 got a red-CI message after the merge.

Stop Rule 1 (`session-not-ended`) matched only a Card in Done or not known to the StateKeeper. The Facts held no state
of the Card's issue, so a closed Card in Build got no Stop, and an Engineer with no hooks got no Stop at all.

The saved Facts of such a Card held the merge already, so a restart published no Event for it
([0011](0011-facts-in-sqlite.md)), and nothing moved it.

The Owner: "So long as it works within our rules, I'm ok with it." A merge is the Owner's approval
([0024](0024-two-owner-approvals.md)).

## Decision

The Engineer of conductor#171 decided, on the TechLead's design on the Card:

- **A merged pull request ends the walk after `DraftToBuild`.** `Lifecycle.walk/3` gives `done` with no fix for a
  merged pull request once `DraftToBuild` passes, in Build, Review or Done, and with every CI result. The Owner's move
  into Build stays the first gate, so a merged Card in Draft stays the Owner's. The Card's design put the clause before
  every CheckStep; that walked a merged Card to Done before the Board Sensor read its column, so the Column Fact
  changed no walk and the CommandPicker moved nothing (the scenario of conductor#20 caught it). The parts that exist do the rest: the CommandPicker
  moves the Card into Done, the `WorkEnded` Event ends the Engineer, and the grants of the Card end.
- **The state of the Card's issue is a Fact.** The `Card` Fact holds it, and Stop Rule 1 matches a closed issue in any
  column. Rule 1 comes before the check of the hooks, so an Engineer with no hooks gets the Stop too.
- **A start moves a saved Card that is behind its column.** At its start, the StateKeeper marks each saved Card whose
  Stage is later than its column; the CommandPicker's move rule decides that. The first Fact of the Card after the
  start publishes its `CardChanged` Event, though the walk did not change. This narrows
  [0011](0011-facts-in-sqlite.md) for those Cards only.
- **The Event waits for the first Fact, not for the start.** The Card proposed a `handle_continue` in the start of the
  StateKeeper. Oban starts after the StateKeeper, so a Command handed in the start would race Oban. The first Poller
  pass runs after Oban starts, and reads each Card in Build and Review.

Rejected: a merged clause in each CheckStep (it spreads one rule over many CheckSteps); a webhook of the Git host on a
merge (a webhook is only a signal, and the walk would still stop before the merge).

## Consequences

- A Card whose pull request merged leaves Build or Review within one Poller pass, whoever merged it.
- The Conductor sends no fix after a merge: no red-CI message, no Fresh Start.
- A merged Card in Draft, or in a column of no Stage, stays in Draft: Conductor does not move it.
- A row of `card_states` saved before this decision holds no state of the issue: Rule 1 treats it as open until the
  next read of the Card.
