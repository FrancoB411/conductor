Feature parity: 79 of 83 closed, 4 open.

<!-- Conductor draws this file (conductor#73). Do not edit it: Conductor draws it again when a dependency changes or a Card closes. -->

# Roadmap Graph

Conductor draws this graph from the dependencies of the open Cards of the milestone in the GitHost.
An arrow `A --> B` means that B waits on A. A closed Card has no node, and a Card outside the milestone has none.
Layer 0 holds the Cards that wait on no open Card: they can go into Build now. A thick border marks them.
A Card of a later layer waits on a Card of the layer before it.

```mermaid
flowchart LR
  conductor_375["conductor#375: The repo builds the public site, the landing page and the Docs at /docs, as static files, and the landing page links to GitHub and the Docs"]
  conductor_376["conductor#376: CI scans the whole git history for secrets, so the repo is safe to mirror to GitHub"]
  conductor_382["conductor#382: A closed Card gets no new Stop, so it never sticks on the Progress page or sends a false Delay"]
  conductor_383["conductor#383: Every app page shows the side-panel icon at each width, and on a wide screen it closes and opens the side menu column"]
  classDef ready stroke-width:4px
  class conductor_375,conductor_376,conductor_382,conductor_383 ready
```

## Waits on Cards outside the milestone

None.


## Layer 0

- conductor#375: The repo builds the public site, the landing page and the Docs at /docs, as static files, and the landing page links to GitHub and the Docs
- conductor#376: CI scans the whole git history for secrets, so the repo is safe to mirror to GitHub
- conductor#382: A closed Card gets no new Stop, so it never sticks on the Progress page or sends a false Delay
- conductor#383: Every app page shows the side-panel icon at each width, and on a wide screen it closes and opens the side menu column

## The longest chain

No Card waits on another.

## Cycles

None.
