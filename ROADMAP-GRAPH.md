Feature parity: 74 of 76 closed, 2 open.

<!-- Conductor draws this file (conductor#73). Do not edit it: Conductor draws it again when a dependency changes or a Card closes. -->

# Roadmap Graph

Conductor draws this graph from the dependencies of the open Cards of the milestone in the GitHost.
An arrow `A --> B` means that B waits on A. A closed Card has no node, and a Card outside the milestone has none.
Layer 0 holds the Cards that wait on no open Card: they can go into Build now. A thick border marks them.
A Card of a later layer waits on a Card of the layer before it.

```mermaid
flowchart LR
  conductor_364["conductor#364: The landing page has the theme switch, follows the system theme at first, shows a legible subtitle in light mode, and has no tool icon animations"]
  conductor_370["conductor#370: Every page of Conductor shows the Conductor wing favicon of conductor.dendral.net, in a dark and a light version"]
  classDef ready stroke-width:4px
  class conductor_364,conductor_370 ready
```

## Waits on Cards outside the milestone

None.


## Layer 0

- conductor#364: The landing page has the theme switch, follows the system theme at first, shows a legible subtitle in light mode, and has no tool icon animations
- conductor#370: Every page of Conductor shows the Conductor wing favicon of conductor.dendral.net, in a dark and a light version

## The longest chain

No Card waits on another.

## Cycles

None.
