Feature parity: 54 of 61 closed, 7 open.

<!-- Conductor draws this file (conductor#73). Do not edit it: Conductor draws it again when a dependency changes or a Card closes. -->

# Roadmap Graph

Conductor draws this graph from the dependencies of the open Cards of the milestone in the GitHost.
An arrow `A --> B` means that B waits on A. A closed Card has no node, and a Card outside the milestone has none.
Layer 0 holds the Cards that wait on no open Card: they can go into Build now. A thick border marks them.
A Card of a later layer waits on a Card of the layer before it.

```mermaid
flowchart LR
  conductor_46["conductor#46: The Owner opens Conductor on port 4010 and sees the Code Conductor landing page, not the Phoenix default page"]
  conductor_81["conductor#81: Each AI session, when it starts, restarts, is cleared or is compacted, gets its context: how to communicate, the guides, its tools and its task"]
  conductor_182["conductor#182: The Owner sees each Card's state, its time and the Delays on the Progress page, which replaces the Board labels"]
  conductor_203["conductor#203: The Owner sets how many Engineers run at one time on the Controls page, and a Card in Build waits its turn in Board order"]
  conductor_327["conductor#327: Conductor starts the Engineer of a Card whose repo name has capitals, such as Dendral-Platform"]
  conductor_328["conductor#328: make start gives Conductor every setting of .env.example, so the Delay emails reach the Owner"]
  conductor_336["conductor#336: The Owner sets a runtime Setting, such as the Engineer limit, with one line in the TechLead chat, also from the phone"]
  classDef ready stroke-width:4px
  class conductor_46,conductor_81,conductor_182,conductor_203,conductor_327,conductor_328,conductor_336 ready
```

## Waits on Cards outside the milestone

- Dendral-Platform#738: The tech lead's session start loads the newest dated hand-off, and the old state file tech-lead-now.md is retired, which conductor#81 waits on.


## Layer 0

- conductor#46: The Owner opens Conductor on port 4010 and sees the Code Conductor landing page, not the Phoenix default page
- conductor#81: Each AI session, when it starts, restarts, is cleared or is compacted, gets its context: how to communicate, the guides, its tools and its task
- conductor#182: The Owner sees each Card's state, its time and the Delays on the Progress page, which replaces the Board labels
- conductor#203: The Owner sets how many Engineers run at one time on the Controls page, and a Card in Build waits its turn in Board order
- conductor#327: Conductor starts the Engineer of a Card whose repo name has capitals, such as Dendral-Platform
- conductor#328: make start gives Conductor every setting of .env.example, so the Delay emails reach the Owner
- conductor#336: The Owner sets a runtime Setting, such as the Engineer limit, with one line in the TechLead chat, also from the phone

## The longest chain

No Card waits on another.

## Cycles

None.
