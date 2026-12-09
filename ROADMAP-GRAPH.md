Feature parity: 83 of 92 closed, 9 open.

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
  conductor_387["conductor#387: The landing page fades in straight onto the 3D motion, and it loads a still picture only when the motion cannot run"]
  conductor_388["conductor#388: The repo keeps Conductor's square avatar, drawn from the favicon, as an SVG source and a 1024 px PNG"]
  conductor_389["conductor#389: The README speaks to the public: why Conductor exists, how it works and a three-step start, under an MIT license"]
  conductor_390["conductor#390: Conductor deletes a Card's branch when it merges the pull request, and the 154 branches already merged are gone from Gitea and GitHub"]
  conductor_393["conductor#393: Conductor runs a Phoenix LiveView with the fix for CVE-2026-144442, so the Code Scan of every pull request passes again"]
  conductor_396["conductor#396: The Storybook shows a story for each component that a page uses, and a test fails when a page uses a component with no story"]
  conductor_398["conductor#398: GitHub shows only master: CI pushes each new master to GitHub after the history scan passes, and no work-in-progress branch reaches GitHub"]
  classDef ready stroke-width:4px
  class conductor_383,conductor_385,conductor_387,conductor_388,conductor_389,conductor_390,conductor_393,conductor_396,conductor_398 ready
```

## Waits on Cards outside the milestone

None.


## Layer 0

- conductor#383: Every app page shows the side-panel icon at each width, and the side menu slides in and out smoothly at each width
- conductor#385: The coverage step of CI passes on a pull request whose branch is behind master, as nothing in the test job changes the git state that the step reads
- conductor#387: The landing page fades in straight onto the 3D motion, and it loads a still picture only when the motion cannot run
- conductor#388: The repo keeps Conductor's square avatar, drawn from the favicon, as an SVG source and a 1024 px PNG
- conductor#389: The README speaks to the public: why Conductor exists, how it works and a three-step start, under an MIT license
- conductor#390: Conductor deletes a Card's branch when it merges the pull request, and the 154 branches already merged are gone from Gitea and GitHub
- conductor#393: Conductor runs a Phoenix LiveView with the fix for CVE-2026-144442, so the Code Scan of every pull request passes again
- conductor#396: The Storybook shows a story for each component that a page uses, and a test fails when a page uses a component with no story
- conductor#398: GitHub shows only master: CI pushes each new master to GitHub after the history scan passes, and no work-in-progress branch reaches GitHub

## The longest chain

No Card waits on another.

## Cycles

None.
