Feature parity: 71 of 74 closed, 3 open.

<!-- Conductor draws this file (conductor#73). Do not edit it: Conductor draws it again when a dependency changes or a Card closes. -->

# Roadmap Graph

Conductor draws this graph from the dependencies of the open Cards of the milestone in the GitHost.
An arrow `A --> B` means that B waits on A. A closed Card has no node, and a Card outside the milestone has none.
Layer 0 holds the Cards that wait on no open Card: they can go into Build now. A thick border marks them.
A Card of a later layer waits on a Card of the layer before it.

```mermaid
flowchart LR
  conductor_362["conductor#362: The TechLead keeps one session through compaction and never restarts itself only because its context fills, so the Owner's chat is never archived"]
  conductor_363["conductor#363: make start opens a start page that links to the Progress page, the Controls page and the Docs, and no page links to a page that does not exist"]
  conductor_364["conductor#364: The landing page has the theme switch, follows the system theme at first, shows a legible subtitle in light mode, and has no tool icon animations"]
  classDef ready stroke-width:4px
  class conductor_362,conductor_363,conductor_364 ready
```

## Waits on Cards outside the milestone

None.


## Layer 0

- conductor#362: The TechLead keeps one session through compaction and never restarts itself only because its context fills, so the Owner's chat is never archived
- conductor#363: make start opens a start page that links to the Progress page, the Controls page and the Docs, and no page links to a page that does not exist
- conductor#364: The landing page has the theme switch, follows the system theme at first, shows a legible subtitle in light mode, and has no tool icon animations

## The longest chain

No Card waits on another.

## Cycles

None.
