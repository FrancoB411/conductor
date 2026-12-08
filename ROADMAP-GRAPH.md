Feature parity: 75 of 77 closed, 2 open.

<!-- Conductor draws this file (conductor#73). Do not edit it: Conductor draws it again when a dependency changes or a Card closes. -->

# Roadmap Graph

Conductor draws this graph from the dependencies of the open Cards of the milestone in the GitHost.
An arrow `A --> B` means that B waits on A. A closed Card has no node, and a Card outside the milestone has none.
Layer 0 holds the Cards that wait on no open Card: they can go into Build now. A thick border marks them.
A Card of a later layer waits on a Card of the layer before it.

```mermaid
flowchart LR
  conductor_364["conductor#364: The landing page has the theme switch, follows the system theme at first, shows a legible subtitle in light mode, and has no tool icon animations"]
  conductor_372["conductor#372: The Docs open on the README page, as each README of the repo has its own page name, and a test follows the real Docs from their start page"]
  classDef ready stroke-width:4px
  class conductor_364,conductor_372 ready
```

## Waits on Cards outside the milestone

None.


## Layer 0

- conductor#364: The landing page has the theme switch, follows the system theme at first, shows a legible subtitle in light mode, and has no tool icon animations
- conductor#372: The Docs open on the README page, as each README of the repo has its own page name, and a test follows the real Docs from their start page

## The longest chain

No Card waits on another.

## Cycles

None.
