Feature parity: 60 of 69 closed, 9 open.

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
  conductor_336["conductor#336: The Owner sets a runtime Setting, such as the Engineer limit, with one line in the TechLead chat, also from the phone"]
  conductor_339["conductor#339: An Engineer no longer gets a red CI because master moved: Conductor's MasterCurrent Check updates the branch, and the PR current CI check is removed"]
  conductor_341["conductor#341: An Engineer reads the CI log of its own pull request with the Conductor tool ci_log, so it never needs a Gitea login or token"]
  conductor_343["conductor#343: The Owner reads each time in the Delay email and the to-do list in the Owner's time zone, such as Eastern, not UTC"]
  conductor_349["conductor#349: A grant line that starts with the grant and has more words after it still grants, so the Owner's grant from the phone is never lost"]
  conductor_350["conductor#350: Conductor never sends an Engineer its own comment back, because each Engineer comment carries the from=engineer mark"]
  conductor_351["conductor#351: The unlink scenario test runs on the test clock alone, so it no longer fails a pull request at random"]
  classDef ready stroke-width:4px
  class conductor_81,conductor_182,conductor_336,conductor_339,conductor_341,conductor_343,conductor_349,conductor_350,conductor_351 ready
```

## Waits on Cards outside the milestone

- Dendral-Platform#738: The tech lead's session start loads the newest dated hand-off, and the old state file tech-lead-now.md is retired, which conductor#81 waits on.


## Layer 0

- conductor#81: Each AI session, when it starts, restarts, is cleared or is compacted, gets its context: how to communicate, the guides, its tools and its task
- conductor#182: The Owner sees each Card's state, its time and the Delays on the Progress page, which replaces the Board labels
- conductor#336: The Owner sets a runtime Setting, such as the Engineer limit, with one line in the TechLead chat, also from the phone
- conductor#339: An Engineer no longer gets a red CI because master moved: Conductor's MasterCurrent Check updates the branch, and the PR current CI check is removed
- conductor#341: An Engineer reads the CI log of its own pull request with the Conductor tool ci_log, so it never needs a Gitea login or token
- conductor#343: The Owner reads each time in the Delay email and the to-do list in the Owner's time zone, such as Eastern, not UTC
- conductor#349: A grant line that starts with the grant and has more words after it still grants, so the Owner's grant from the phone is never lost
- conductor#350: Conductor never sends an Engineer its own comment back, because each Engineer comment carries the from=engineer mark
- conductor#351: The unlink scenario test runs on the test clock alone, so it no longer fails a pull request at random

## The longest chain

No Card waits on another.

## Cycles

None.
