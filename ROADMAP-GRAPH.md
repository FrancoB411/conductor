Feature parity: 82 of 85 closed, 3 open.

<!-- Conductor draws this file (conductor#73). Do not edit it: Conductor draws it again when a dependency changes or a Card closes. -->

# Roadmap Graph

Conductor draws this graph from the dependencies of the open Cards of the milestone in the GitHost.
An arrow `A --> B` means that B waits on A. A closed Card has no node, and a Card outside the milestone has none.
Layer 0 holds the Cards that wait on no open Card: they can go into Build now. A thick border marks them.
A Card of a later layer waits on a Card of the layer before it.

```mermaid
flowchart LR
  conductor_383["conductor#383: Every app page shows the side-panel icon at each width, and the side menu slides in and out smoothly at each width"]
  conductor_385["conductor#385: The coverage step of CI passes on a pull request whose branch is behind master, as nothing in the test job changes the git state that the step reads"]
  conductor_386["conductor#386: The Owner grants a move into Build in plain words, such as #quot;put 383 and 385 in build#quot;, and Conductor still grants only what the Owner wrote"]
  classDef ready stroke-width:4px
  class conductor_383,conductor_385,conductor_386 ready
```

## Waits on Cards outside the milestone

None.


## Layer 0

- conductor#383: Every app page shows the side-panel icon at each width, and the side menu slides in and out smoothly at each width
- conductor#385: The coverage step of CI passes on a pull request whose branch is behind master, as nothing in the test job changes the git state that the step reads
- conductor#386: The Owner grants a move into Build in plain words, such as "put 383 and 385 in build", and Conductor still grants only what the Owner wrote

## The longest chain

No Card waits on another.

## Cycles

None.
