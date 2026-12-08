Feature parity: 57 of 66 closed, 9 open.

<!-- Conductor draws this file (conductor#73). Do not edit it: Conductor draws it again when a dependency changes or a Card closes. -->

# Roadmap Graph

Conductor draws this graph from the dependencies of the open Cards of the milestone in the GitHost.
An arrow `A --> B` means that B waits on A. A closed Card has no node, and a Card outside the milestone has none.
Layer 0 holds the Cards that wait on no open Card: they can go into Build now. A thick border marks them.
A Card of a later layer waits on a Card of the layer before it.

```mermaid
flowchart LR
  conductor_81["conductor#81: Each AI session, when it starts, restarts, is cleared or is compacted, gets its context: how to communicate, the guides, its tools and its task"]
  conductor_182["conductor#182: The Owner sees each Card's state, its time and the Delays on the Progress page, which replaces the Board labels"]
  conductor_203["conductor#203: The Owner sets how many Engineers run at one time on the Controls page, and a Card in Build waits its turn in Board order"]
  conductor_336["conductor#336: The Owner sets a runtime Setting, such as the Engineer limit, with one line in the TechLead chat, also from the phone"]
  conductor_338["conductor#338: The TechLead links and unlinks the Cards that a Card waits on with Conductor tools, so a stale dependency never blocks a Card"]
  conductor_339["conductor#339: An Engineer no longer gets a red CI because master moved: Conductor's MasterCurrent Check updates the branch, and the PR current CI check is removed"]
  conductor_341["conductor#341: An Engineer reads the CI log of its own pull request with the Conductor tool ci_log, so it never needs a Gitea login or token"]
  conductor_342["conductor#342: The session-end wrapper test allows 10 seconds, so a busy CI machine no longer fails it while the wrapper works"]
  conductor_343["conductor#343: The Owner reads each time in the Delay email and the to-do list in the Owner's time zone, such as Eastern, not UTC"]
  classDef ready stroke-width:4px
  class conductor_81,conductor_182,conductor_203,conductor_336,conductor_338,conductor_339,conductor_341,conductor_342,conductor_343 ready
```

## Waits on Cards outside the milestone

- Dendral-Platform#738: The tech lead's session start loads the newest dated hand-off, and the old state file tech-lead-now.md is retired, which conductor#81 waits on.


## Layer 0

- conductor#81: Each AI session, when it starts, restarts, is cleared or is compacted, gets its context: how to communicate, the guides, its tools and its task
- conductor#182: The Owner sees each Card's state, its time and the Delays on the Progress page, which replaces the Board labels
- conductor#203: The Owner sets how many Engineers run at one time on the Controls page, and a Card in Build waits its turn in Board order
- conductor#336: The Owner sets a runtime Setting, such as the Engineer limit, with one line in the TechLead chat, also from the phone
- conductor#338: The TechLead links and unlinks the Cards that a Card waits on with Conductor tools, so a stale dependency never blocks a Card
- conductor#339: An Engineer no longer gets a red CI because master moved: Conductor's MasterCurrent Check updates the branch, and the PR current CI check is removed
- conductor#341: An Engineer reads the CI log of its own pull request with the Conductor tool ci_log, so it never needs a Gitea login or token
- conductor#342: The session-end wrapper test allows 10 seconds, so a busy CI machine no longer fails it while the wrapper works
- conductor#343: The Owner reads each time in the Delay email and the to-do list in the Owner's time zone, such as Eastern, not UTC

## The longest chain

No Card waits on another.

## Cycles

None.
