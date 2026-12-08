Feature parity: 69 of 71 closed, 2 open.

<!-- Conductor draws this file (conductor#73). Do not edit it: Conductor draws it again when a dependency changes or a Card closes. -->

# Roadmap Graph

Conductor draws this graph from the dependencies of the open Cards of the milestone in the GitHost.
An arrow `A --> B` means that B waits on A. A closed Card has no node, and a Card outside the milestone has none.
Layer 0 holds the Cards that wait on no open Card: they can go into Build now. A thick border marks them.
A Card of a later layer waits on a Card of the layer before it.

```mermaid
flowchart LR
  conductor_358["conductor#358: The Progress page shows each to-do item of no Card, such as a failed Deploy that the TechLead did not see, and never crashes on it"]
  conductor_359["conductor#359: A Card in Build that waits its turn for an Engineer shows waiting for an Engineer, and Conductor sends no Delay for it"]
  classDef ready stroke-width:4px
  class conductor_358,conductor_359 ready
```

## Waits on Cards outside the milestone

None.


## Layer 0

- conductor#358: The Progress page shows each to-do item of no Card, such as a failed Deploy that the TechLead did not see, and never crashes on it
- conductor#359: A Card in Build that waits its turn for an Engineer shows waiting for an Engineer, and Conductor sends no Delay for it

## The longest chain

No Card waits on another.

## Cycles

None.
