Feature parity: 68 of 69 closed, 1 open.

<!-- Conductor draws this file (conductor#73). Do not edit it: Conductor draws it again when a dependency changes or a Card closes. -->

# Roadmap Graph

Conductor draws this graph from the dependencies of the open Cards of the milestone in the GitHost.
An arrow `A --> B` means that B waits on A. A closed Card has no node, and a Card outside the milestone has none.
Layer 0 holds the Cards that wait on no open Card: they can go into Build now. A thick border marks them.
A Card of a later layer waits on a Card of the layer before it.

```mermaid
flowchart LR
  conductor_341["conductor#341: An Engineer reads the CI log of its own pull request with the Conductor tool ci_log, so it never needs a Gitea login or token"]
  classDef ready stroke-width:4px
  class conductor_341 ready
```

## Waits on Cards outside the milestone

None.


## Layer 0

- conductor#341: An Engineer reads the CI log of its own pull request with the Conductor tool ci_log, so it never needs a Gitea login or token

## The longest chain

No Card waits on another.

## Cycles

None.
