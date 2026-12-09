Feature parity: 77 of 81 closed, 4 open.

<!-- Conductor draws this file (conductor#73). Do not edit it: Conductor draws it again when a dependency changes or a Card closes. -->

# Roadmap Graph

Conductor draws this graph from the dependencies of the open Cards of the milestone in the GitHost.
An arrow `A --> B` means that B waits on A. A closed Card has no node, and a Card outside the milestone has none.
Layer 0 holds the Cards that wait on no open Card: they can go into Build now. A thick border marks them.
A Card of a later layer waits on a Card of the layer before it.

```mermaid
flowchart LR
  conductor_374["conductor#374: A new copy of Conductor starts with its own release settings, so a config change reaches the very next Deploy"]
  conductor_375["conductor#375: The repo builds the public site, the landing page and the Docs at /docs, as static files, and the landing page links to GitHub and the Docs"]
  conductor_376["conductor#376: CI scans the whole git history for secrets, so the repo is safe to mirror to GitHub"]
  conductor_377["conductor#377: The favicons show in the live app, as Conductor serves the digested icon files that each page links"]
  classDef ready stroke-width:4px
  class conductor_374,conductor_375,conductor_376,conductor_377 ready
```

## Waits on Cards outside the milestone

None.


## Layer 0

- conductor#374: A new copy of Conductor starts with its own release settings, so a config change reaches the very next Deploy
- conductor#375: The repo builds the public site, the landing page and the Docs at /docs, as static files, and the landing page links to GitHub and the Docs
- conductor#376: CI scans the whole git history for secrets, so the repo is safe to mirror to GitHub
- conductor#377: The favicons show in the live app, as Conductor serves the digested icon files that each page links

## The longest chain

No Card waits on another.

## Cycles

None.
