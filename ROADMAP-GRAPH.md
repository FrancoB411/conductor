Feature parity: 86 of 93 closed, 7 open.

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
  conductor_390["conductor#390: Conductor deletes a Card's branch when it merges the pull request, and the 154 branches already merged are gone from Gitea and GitHub"]
  conductor_396["conductor#396: The Storybook shows a story for each component that a page uses, and a test fails when a page uses a component with no story"]
  conductor_402["conductor#402: No pull request waits on the GitHub publish job: it runs in its own push-to-master workflow, so Conductor never counts it as a required check"]
  classDef ready stroke-width:4px
  class conductor_383,conductor_385,conductor_387,conductor_388,conductor_390,conductor_396,conductor_402 ready
```

## Waits on Cards outside the milestone

None.


## Layer 0

- conductor#383: Every app page shows the side-panel icon at each width, and the side menu slides in and out smoothly at each width
- conductor#385: The coverage step of CI passes on a pull request whose branch is behind master, as nothing in the test job changes the git state that the step reads
- conductor#387: The landing page fades in straight onto the 3D motion, and it loads a still picture only when the motion cannot run
- conductor#388: The repo keeps Conductor's square avatar, drawn from the favicon, as an SVG source and a 1024 px PNG
- conductor#390: Conductor deletes a Card's branch when it merges the pull request, and the 154 branches already merged are gone from Gitea and GitHub
- conductor#396: The Storybook shows a story for each component that a page uses, and a test fails when a page uses a component with no story
- conductor#402: No pull request waits on the GitHub publish job: it runs in its own push-to-master workflow, so Conductor never counts it as a required check

## The longest chain

No Card waits on another.

## Cycles

None.
