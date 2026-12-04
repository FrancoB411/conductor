<!-- Conductor draws this file (conductor#73). Do not edit it: Conductor draws it again when a dependency changes or a Card closes. -->

# Roadmap Graph

Conductor draws this graph from the dependencies of the open Cards in the GitHost.
An arrow `A --> B` means that B waits on A. A closed Card has no node.
Layer 0 holds the Cards that wait on no open Card: they can go into Build now. A thick border marks them.
A Card of a later layer waits on a Card of the layer before it.

```mermaid
flowchart LR
  Dendral_Platform_720["Dendral-Platform#720: The Owner runs Hermes on the workstation with its OpenRouter setup, rebuilt from the server's nightly backup"]
  Dendral_Platform_738["Dendral-Platform#738: The tech lead's session start loads the newest dated hand-off, and the old state file tech-lead-now.md is retired"]
  conductor_13["conductor#13: Each time an Engineer takes WIP off, Conductor reminds it to bring the card, the design doc and the decision log up to date"]
  conductor_46["conductor#46: The Owner opens Conductor on port 4010 and sees the Code Conductor landing page, not the Phoenix default page"]
  conductor_49["conductor#49: A Command whose check fails tries to pass it; Conductor stops a Card only for a decision a person must make"]
  conductor_51["conductor#51: Future design card: the Owner sees every decision record of a repo, with the Card and pull request that made it"]
  conductor_54["conductor#54: The Owner sees each Check of a Card on its pull request, and the build keeps the old words CheckStep, Runner and Observer out of Conductor"]
  conductor_57["conductor#57: The Engineer always works from the latest Card state, without a reminder or a prompt"]
  conductor_58["conductor#58: When a Card is done, Conductor ends its Engineer, and the Engineer leaves the Owner's sidebar"]
  conductor_59["conductor#59: Conductor writes each action that it takes, with its reason, into a log that the Owner and the TechLead read"]
  conductor_68["conductor#68: The TechLead session restarts when its context fills, and the restart fires"]
  conductor_70["conductor#70: A risk Check scores each Card, its Score picks the check list, and the Owner sees the Ready Cards ranked by hours saved per hour of build"]
  conductor_75["conductor#75: Every tmux call of the Engineer Adapter goes through one module, so a second AI Coding Tool reuses it"]
  conductor_78["conductor#78: Communication in Conductor follows the communication style guide"]
  conductor_81["conductor#81: Each AI session, when it starts, restarts, is cleared or is compacted, gets its context: how to communicate, the guides, its tools and its task"]
  conductor_83["conductor#83: Each Card shows what it is doing and for how long, and each Delay alerts the Owner"]
  conductor_94["conductor#94: The TechLead reads the Punch list of Stops through the API, and Conductor sets the merge time budget from its own merge history"]
  conductor_107["conductor#107: Each Card's Engineer runs as its own Linux user, so no Engineer can read or forge another Card's token"]
  conductor_114["conductor#114: A merge that changes Conductor's Erlang or Elixir version goes live on the new version, with no restart by hand"]
  conductor_115["conductor#115: Conductor reads all its settings from its own .env, named in .env.example, so anyone can run it with no Dendral setup"]
  conductor_117["conductor#117: When an Engineer session ends, Conductor records its exit and its token counts, even after a crash"]
  conductor_121["conductor#121: Conductor knows from the Engineer's hooks if it is working, idle or asking, with no state file (the EngineerState Sensor)"]
  conductor_122["conductor#122: Each Transition runs every CheckStep of card-lifecycle.md, so a Card moves only when the design says it may"]
  conductor_123["conductor#123: The Board Sensor reads the Board with few Gitea calls, and a Card taken off the Board leaves its column"]
  conductor_124["conductor#124: The Secret Scan verifies the gitleaks download, Credo checks alias use and named processes, and the migrate check reads an ENTRYPOINT"]
  conductor_126["conductor#126: The tool policy closes the gaps of its first build: live grants at a session start, labels by id, and the time from the StateKeeper"]
  conductor_127["conductor#127: Every recorded cassette passes the secret filter, so no token or address reaches the repo"]
  conductor_132["conductor#132: Conductor answers at one fixed address on port 4010, whichever copy works now (the front door)"]
  conductor_133["conductor#133: A Card names a locked file only by its whole name, so a longer file name does not count"]
  conductor_134["conductor#134: Card 40's hand-over scenario passes on every run, so a red CI on it always means a real bug"]
  conductor_135["conductor#135: Every law of Conductor's Core holds for any input, because property tests check each one and the testing guide says when to use each check"]
  conductor_136["conductor#136: The Owner sees where agents fail to follow Conductor's design, and how the design can make it easier to follow"]
  conductor_137["conductor#137: Each law of Conductor's Core is written down, with the cheapest check that proves it"]
  conductor_138["conductor#138: The Owner sees where Conductor's code base deviates from its design, with each real break proposed as a card"]
  conductor_139["conductor#139: Four Fable passes give the Owner a reviewed design, where agents fail to follow it, and where the code deviates from it"]
  conductor_140["conductor#140: The Gitea adapter tests pass the same way on a slow or busy machine"]
  conductor_141["conductor#141: The Deploy test #quot;the Owner deletes the failed-commit file#quot; passes on every run, so a red CI on it always means a real bug"]
  conductor_145["conductor#145: The Owner sees where Conductor's design can be simpler or better for its four goals, so agents follow it more easily"]
  conductor_150["conductor#150: The Owner sees which harness features Conductor lacks, and picks the ones Conductor builds"]
  conductor_153["conductor#153: Dendral-Platform Cards run on Conductor, so a platform Card moves from Draft to merged with no harness step"]
  conductor_157["conductor#157: Any team can read and reuse Conductor's docs, because its guide sets generic phrasing"]
  conductor_159["conductor#159: A developer or their agent builds a new Conductor Adapter from the docs alone, proven by a Hermes Agent Adapter for the Engineer and then the TechLead"]
  conductor_160["conductor#160: Conductor links a pull request to its Card by the same rule Gitea uses to close the Card"]
  conductor_161["conductor#161: A roadmap redraw does not put every open Card's pull request behind master"]
  conductor_165["conductor#165: Conductor reviews each Card's pull request against its Card and the guides before it merges, and the review never loops"]
  conductor_121 --> conductor_13
  conductor_57 --> conductor_49
  conductor_121 --> conductor_68
  Dendral_Platform_738 --> conductor_81
  conductor_137 --> conductor_135
  conductor_145 --> conductor_136
  conductor_136 --> conductor_138
  conductor_159 --> conductor_139
  conductor_145 --> conductor_139
  conductor_138 --> conductor_139
  conductor_136 --> conductor_139
  conductor_150 --> conductor_153
  conductor_138 --> conductor_159
  Dendral_Platform_720 --> conductor_159
  classDef ready stroke-width:4px
  class Dendral_Platform_720,Dendral_Platform_738,conductor_46,conductor_51,conductor_54,conductor_57,conductor_58,conductor_59,conductor_70,conductor_75,conductor_78,conductor_83,conductor_94,conductor_107,conductor_114,conductor_115,conductor_117,conductor_121,conductor_122,conductor_123,conductor_124,conductor_126,conductor_127,conductor_132,conductor_133,conductor_134,conductor_137,conductor_140,conductor_141,conductor_145,conductor_150,conductor_157,conductor_160,conductor_161,conductor_165 ready
```

## Layer 0

- Dendral-Platform#720: The Owner runs Hermes on the workstation with its OpenRouter setup, rebuilt from the server's nightly backup
- Dendral-Platform#738: The tech lead's session start loads the newest dated hand-off, and the old state file tech-lead-now.md is retired
- conductor#46: The Owner opens Conductor on port 4010 and sees the Code Conductor landing page, not the Phoenix default page
- conductor#51: Future design card: the Owner sees every decision record of a repo, with the Card and pull request that made it
- conductor#54: The Owner sees each Check of a Card on its pull request, and the build keeps the old words CheckStep, Runner and Observer out of Conductor
- conductor#57: The Engineer always works from the latest Card state, without a reminder or a prompt
- conductor#58: When a Card is done, Conductor ends its Engineer, and the Engineer leaves the Owner's sidebar
- conductor#59: Conductor writes each action that it takes, with its reason, into a log that the Owner and the TechLead read
- conductor#70: A risk Check scores each Card, its Score picks the check list, and the Owner sees the Ready Cards ranked by hours saved per hour of build
- conductor#75: Every tmux call of the Engineer Adapter goes through one module, so a second AI Coding Tool reuses it
- conductor#78: Communication in Conductor follows the communication style guide
- conductor#83: Each Card shows what it is doing and for how long, and each Delay alerts the Owner
- conductor#94: The TechLead reads the Punch list of Stops through the API, and Conductor sets the merge time budget from its own merge history
- conductor#107: Each Card's Engineer runs as its own Linux user, so no Engineer can read or forge another Card's token
- conductor#114: A merge that changes Conductor's Erlang or Elixir version goes live on the new version, with no restart by hand
- conductor#115: Conductor reads all its settings from its own .env, named in .env.example, so anyone can run it with no Dendral setup
- conductor#117: When an Engineer session ends, Conductor records its exit and its token counts, even after a crash
- conductor#121: Conductor knows from the Engineer's hooks if it is working, idle or asking, with no state file (the EngineerState Sensor)
- conductor#122: Each Transition runs every CheckStep of card-lifecycle.md, so a Card moves only when the design says it may
- conductor#123: The Board Sensor reads the Board with few Gitea calls, and a Card taken off the Board leaves its column
- conductor#124: The Secret Scan verifies the gitleaks download, Credo checks alias use and named processes, and the migrate check reads an ENTRYPOINT
- conductor#126: The tool policy closes the gaps of its first build: live grants at a session start, labels by id, and the time from the StateKeeper
- conductor#127: Every recorded cassette passes the secret filter, so no token or address reaches the repo
- conductor#132: Conductor answers at one fixed address on port 4010, whichever copy works now (the front door)
- conductor#133: A Card names a locked file only by its whole name, so a longer file name does not count
- conductor#134: Card 40's hand-over scenario passes on every run, so a red CI on it always means a real bug
- conductor#137: Each law of Conductor's Core is written down, with the cheapest check that proves it
- conductor#140: The Gitea adapter tests pass the same way on a slow or busy machine
- conductor#141: The Deploy test "the Owner deletes the failed-commit file" passes on every run, so a red CI on it always means a real bug
- conductor#145: The Owner sees where Conductor's design can be simpler or better for its four goals, so agents follow it more easily
- conductor#150: The Owner sees which harness features Conductor lacks, and picks the ones Conductor builds
- conductor#157: Any team can read and reuse Conductor's docs, because its guide sets generic phrasing
- conductor#160: Conductor links a pull request to its Card by the same rule Gitea uses to close the Card
- conductor#161: A roadmap redraw does not put every open Card's pull request behind master
- conductor#165: Conductor reviews each Card's pull request against its Card and the guides before it merges, and the review never loops

## Layer 1

- conductor#13: Each time an Engineer takes WIP off, Conductor reminds it to bring the card, the design doc and the decision log up to date
- conductor#49: A Command whose check fails tries to pass it; Conductor stops a Card only for a decision a person must make
- conductor#68: The TechLead session restarts when its context fills, and the restart fires
- conductor#81: Each AI session, when it starts, restarts, is cleared or is compacted, gets its context: how to communicate, the guides, its tools and its task
- conductor#135: Every law of Conductor's Core holds for any input, because property tests check each one and the testing guide says when to use each check
- conductor#136: The Owner sees where agents fail to follow Conductor's design, and how the design can make it easier to follow
- conductor#153: Dendral-Platform Cards run on Conductor, so a platform Card moves from Draft to merged with no harness step

## Layer 2

- conductor#138: The Owner sees where Conductor's code base deviates from its design, with each real break proposed as a card

## Layer 3

- conductor#159: A developer or their agent builds a new Conductor Adapter from the docs alone, proven by a Hermes Agent Adapter for the Engineer and then the TechLead

## Layer 4

- conductor#139: Four Fable passes give the Owner a reviewed design, where agents fail to follow it, and where the code deviates from it

## The longest chain

conductor#145 --> conductor#136 --> conductor#138 --> conductor#159 --> conductor#139 (5 Cards)

## Cycles

None.
