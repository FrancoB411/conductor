Feature parity: 41 of 60 closed, 19 open.

<!-- Conductor draws this file (conductor#73). Do not edit it: Conductor draws it again when a dependency changes or a Card closes. -->

# Roadmap Graph

Conductor draws this graph from the dependencies of the open Cards of the milestone in the GitHost.
An arrow `A --> B` means that B waits on A. A closed Card has no node, and a Card outside the milestone has none.
Layer 0 holds the Cards that wait on no open Card: they can go into Build now. A thick border marks them.
A Card of a later layer waits on a Card of the layer before it.

```mermaid
flowchart LR
  conductor_46["conductor#46: The Owner opens Conductor on port 4010 and sees the Code Conductor landing page, not the Phoenix default page"]
  conductor_78["conductor#78: Communication in Conductor follows the communication style guide"]
  conductor_81["conductor#81: Each AI session, when it starts, restarts, is cleared or is compacted, gets its context: how to communicate, the guides, its tools and its task"]
  conductor_94["conductor#94: The TechLead reads the Punch list of Stops through the API, and Conductor sets the merge time budget from its own merge history"]
  conductor_124["conductor#124: The Secret Scan verifies the gitleaks download, Credo checks alias use and named processes, and the migrate check reads an ENTRYPOINT"]
  conductor_153["conductor#153: Dendral-Platform Cards run on Conductor, so a platform Card moves from Draft to merged with no harness step"]
  conductor_159["conductor#159: A developer or their agent builds a new Conductor Adapter from the docs alone, proven by a Hermes Agent Adapter for the Engineer and then the TechLead"]
  conductor_182["conductor#182: The Owner sees each Card's state, its time and the Delays on the Progress page, which replaces the Board labels"]
  conductor_203["conductor#203: The Owner sets how many Engineers run at one time on the Controls page, and a Card in Build waits its turn in Board order"]
  conductor_208["conductor#208: Conductor reads and starts the Deploy of a Card's app through a Coolify Adapter, so a merged Card shows whether its app went live"]
  conductor_271["conductor#271: The TechLead runs as its own Linux user, so it cannot sign a token or forge a line of the Owner"]
  conductor_272["conductor#272: The Owner proves itself on a Unix socket, so no local relay acts as the Owner"]
  conductor_273["conductor#273: The ClaudeCode Adapter reaches Engineers in the Engineer folder no more, once every Engineer runs as its Card's Linux user"]
  conductor_307["conductor#307: A merge job whose pull request is already merged ends as a success, so no job of a Done Card retries for days"]
  conductor_308["conductor#308: A merge refused because master moved updates the branch at once, so two merges in the same second never leave a Card waiting for hours"]
  conductor_309["conductor#309: A Command that fails 3 times stops, and the Owner gets a Delay instead of hours of retries"]
  conductor_310["conductor#310: The TechLead starts with the homework rule and the communication style guide, and the Stop scan refuses a proposal with no true Checked line"]
  conductor_311["conductor#311: The TechLead session sends its token with each API Command, so it can run Checks again, restart an Engineer and restart itself"]
  conductor_312["conductor#312: A Deploy goes live again: each copy of Conductor runs with no Erlang distribution, so the standby no longer clashes with the working copy's node name"]
  conductor_81 --> conductor_78
  conductor_94 --> conductor_203
  conductor_307 --> conductor_308
  conductor_307 --> conductor_309
  conductor_308 --> conductor_309
  classDef ready stroke-width:4px
  class conductor_46,conductor_81,conductor_94,conductor_124,conductor_153,conductor_159,conductor_182,conductor_208,conductor_271,conductor_272,conductor_273,conductor_307,conductor_310,conductor_311,conductor_312 ready
```

## Waits on Cards outside the milestone

- Dendral-Platform#720: The Owner runs Hermes on the workstation with its OpenRouter setup, rebuilt from the server's nightly backup, which conductor#159 waits on.
- Dendral-Platform#738: The tech lead's session start loads the newest dated hand-off, and the old state file tech-lead-now.md is retired, which conductor#81 waits on.
- conductor#150: The Owner sees which harness features Conductor lacks, and picks the ones Conductor builds, which conductor#153 waits on.


## Layer 0

- conductor#46: The Owner opens Conductor on port 4010 and sees the Code Conductor landing page, not the Phoenix default page
- conductor#81: Each AI session, when it starts, restarts, is cleared or is compacted, gets its context: how to communicate, the guides, its tools and its task
- conductor#94: The TechLead reads the Punch list of Stops through the API, and Conductor sets the merge time budget from its own merge history
- conductor#124: The Secret Scan verifies the gitleaks download, Credo checks alias use and named processes, and the migrate check reads an ENTRYPOINT
- conductor#153: Dendral-Platform Cards run on Conductor, so a platform Card moves from Draft to merged with no harness step
- conductor#159: A developer or their agent builds a new Conductor Adapter from the docs alone, proven by a Hermes Agent Adapter for the Engineer and then the TechLead
- conductor#182: The Owner sees each Card's state, its time and the Delays on the Progress page, which replaces the Board labels
- conductor#208: Conductor reads and starts the Deploy of a Card's app through a Coolify Adapter, so a merged Card shows whether its app went live
- conductor#271: The TechLead runs as its own Linux user, so it cannot sign a token or forge a line of the Owner
- conductor#272: The Owner proves itself on a Unix socket, so no local relay acts as the Owner
- conductor#273: The ClaudeCode Adapter reaches Engineers in the Engineer folder no more, once every Engineer runs as its Card's Linux user
- conductor#307: A merge job whose pull request is already merged ends as a success, so no job of a Done Card retries for days
- conductor#310: The TechLead starts with the homework rule and the communication style guide, and the Stop scan refuses a proposal with no true Checked line
- conductor#311: The TechLead session sends its token with each API Command, so it can run Checks again, restart an Engineer and restart itself
- conductor#312: A Deploy goes live again: each copy of Conductor runs with no Erlang distribution, so the standby no longer clashes with the working copy's node name

## Layer 1

- conductor#78: Communication in Conductor follows the communication style guide
- conductor#203: The Owner sets how many Engineers run at one time on the Controls page, and a Card in Build waits its turn in Board order
- conductor#308: A merge refused because master moved updates the branch at once, so two merges in the same second never leave a Card waiting for hours

## Layer 2

- conductor#309: A Command that fails 3 times stops, and the Owner gets a Delay instead of hours of retries

## The longest chain

conductor#307 --> conductor#308 --> conductor#309 (3 Cards)

## Cycles

None.
