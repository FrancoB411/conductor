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
  conductor_59["conductor#59: Conductor writes each action that it takes, with its reason, into a log that the Owner and the TechLead read"]
  conductor_68["conductor#68: The TechLead session restarts when its context fills, and the restart fires"]
  conductor_70["conductor#70: A risk Check scores each Card, its Score picks the check list, and the Owner sees the Ready Cards ranked by hours saved per hour of build"]
  conductor_75["conductor#75: Every tmux call of the Engineer Adapter goes through one module, so a second AI Coding Tool reuses it"]
  conductor_78["conductor#78: Communication in Conductor follows the communication style guide"]
  conductor_81["conductor#81: Each AI session, when it starts, restarts, is cleared or is compacted, gets its context: how to communicate, the guides, its tools and its task"]
  conductor_94["conductor#94: The TechLead reads the Punch list of Stops through the API, and Conductor sets the merge time budget from its own merge history"]
  conductor_107["conductor#107: Each Card's Engineer runs as its own Linux user, so no Engineer can read or forge another Card's token"]
  conductor_114["conductor#114: A merge that changes Conductor's Erlang or Elixir version goes live on the new version, with no restart by hand"]
  conductor_121["conductor#121: Conductor knows from the Engineer's hooks if it is working, idle or asking, with no state file (the EngineerState Sensor)"]
  conductor_122["conductor#122: Each Transition runs every CheckStep of card-lifecycle.md, so a Card moves only when the design says it may"]
  conductor_123["conductor#123: The Board Sensor reads the Board with few Gitea calls, and a Card taken off the Board leaves its column"]
  conductor_124["conductor#124: The Secret Scan verifies the gitleaks download, Credo checks alias use and named processes, and the migrate check reads an ENTRYPOINT"]
  conductor_126["conductor#126: The tool policy closes the gaps of its first build: live grants at a session start, labels by id, and the time from the StateKeeper"]
  conductor_127["conductor#127: Every recorded cassette passes the secret filter, so no token or address reaches the repo"]
  conductor_132["conductor#132: Conductor answers at one fixed address on port 4010, whichever copy works now (the front door)"]
  conductor_133["conductor#133: A Card names a locked file only by its whole name, so a longer file name does not count"]
  conductor_135["conductor#135: Every law of Conductor's Core holds for any input, because property tests check each one and the testing guide says when to use each check"]
  conductor_139["conductor#139: Four Fable passes give the Owner a reviewed design, where agents fail to follow it, and where the code deviates from it"]
  conductor_141["conductor#141: The Deploy test #quot;the Owner deletes the failed-commit file#quot; passes on every run, so a red CI on it always means a real bug"]
  conductor_150["conductor#150: The Owner sees which harness features Conductor lacks, and picks the ones Conductor builds"]
  conductor_153["conductor#153: Dendral-Platform Cards run on Conductor, so a platform Card moves from Draft to merged with no harness step"]
  conductor_159["conductor#159: A developer or their agent builds a new Conductor Adapter from the docs alone, proven by a Hermes Agent Adapter for the Engineer and then the TechLead"]
  conductor_182["conductor#182: The Owner sees each Card's state, its time and the Delays on the Progress page, which replaces the Board labels"]
  conductor_201["conductor#201: The Owner states a goal as an Epic Feature, and Conductor closes the Epic when the Epic test of its Scenarios passes"]
  conductor_203["conductor#203: The Owner sets how many Engineers run at one time on the Controls page, and a Card in Build waits its turn in Board order"]
  conductor_208["conductor#208: Conductor reads and starts the Deploy of a Card's app through a Coolify Adapter, so a merged Card shows whether its app went live"]
  conductor_222["conductor#222: A refusal by the AI Coding Tool's own guard of a command that the Card names becomes a Wait for the TechLead, so it never stops the Card in silence"]
  conductor_226["conductor#226: A reply to the Owner never holds a session path or a secret pattern, because a hook refuses it before it is sent"]
  conductor_234["conductor#234: The server of a copy writes its own rotating log through Erlang's logger, so rotate-log.sh goes away"]
  conductor_245["conductor#245: Every Saturday morning a Fable review reports on Conductor's code quality, legibility, goals and design, so the Owner reads one report instead of every PR"]
  conductor_248["conductor#248: The Owner approves the release screens as whole pages first, then their shared parts become Storybook components, so the landing page, the Progress page, the public board and the Controls page look like one product"]
  conductor_260["conductor#260: The Engineer gets each check its Card names as a task and the exact fix when one is missing, so each rule has its check and no Card waits on a gate"]
  conductor_271["conductor#271: The TechLead runs as its own Linux user, so it cannot sign a token or forge a line of the Owner"]
  conductor_272["conductor#272: The Owner proves itself on a Unix socket, so no local relay acts as the Owner"]
  conductor_273["conductor#273: The ClaudeCode Adapter reaches Engineers in the Engineer folder no more, once every Engineer runs as its Card's Linux user"]
  conductor_274["conductor#274: The Fresh Start of red CI names the red commit and its failed checks, so the Engineer never restarts blind while CI is red"]
  conductor_275["conductor#275: Each new Wait and Delay reaches the TechLead's session at once, so no Card waits on a person who does not know"]
  conductor_121 --> conductor_13
  conductor_248 --> conductor_46
  conductor_121 --> conductor_68
  conductor_226 --> conductor_78
  conductor_81 --> conductor_78
  conductor_59 --> conductor_78
  Dendral_Platform_738 --> conductor_81
  conductor_226 --> conductor_126
  conductor_222 --> conductor_126
  conductor_159 --> conductor_139
  conductor_150 --> conductor_153
  Dendral_Platform_720 --> conductor_159
  conductor_248 --> conductor_182
  conductor_248 --> conductor_203
  conductor_94 --> conductor_203
  conductor_222 --> conductor_226
  classDef ready stroke-width:4px
  class Dendral_Platform_720,Dendral_Platform_738,conductor_49,conductor_51,conductor_59,conductor_70,conductor_75,conductor_94,conductor_107,conductor_114,conductor_121,conductor_122,conductor_123,conductor_124,conductor_127,conductor_132,conductor_133,conductor_135,conductor_141,conductor_150,conductor_201,conductor_208,conductor_222,conductor_234,conductor_245,conductor_248,conductor_260,conductor_271,conductor_272,conductor_273,conductor_274,conductor_275 ready
```

## Layer 0

- Dendral-Platform#720: The Owner runs Hermes on the workstation with its OpenRouter setup, rebuilt from the server's nightly backup
- Dendral-Platform#738: The tech lead's session start loads the newest dated hand-off, and the old state file tech-lead-now.md is retired
- conductor#49: A Command whose check fails tries to pass it; Conductor stops a Card only for a decision a person must make
- conductor#51: Future design card: the Owner sees every decision record of a repo, with the Card and pull request that made it
- conductor#59: Conductor writes each action that it takes, with its reason, into a log that the Owner and the TechLead read
- conductor#70: A risk Check scores each Card, its Score picks the check list, and the Owner sees the Ready Cards ranked by hours saved per hour of build
- conductor#75: Every tmux call of the Engineer Adapter goes through one module, so a second AI Coding Tool reuses it
- conductor#94: The TechLead reads the Punch list of Stops through the API, and Conductor sets the merge time budget from its own merge history
- conductor#107: Each Card's Engineer runs as its own Linux user, so no Engineer can read or forge another Card's token
- conductor#114: A merge that changes Conductor's Erlang or Elixir version goes live on the new version, with no restart by hand
- conductor#121: Conductor knows from the Engineer's hooks if it is working, idle or asking, with no state file (the EngineerState Sensor)
- conductor#122: Each Transition runs every CheckStep of card-lifecycle.md, so a Card moves only when the design says it may
- conductor#123: The Board Sensor reads the Board with few Gitea calls, and a Card taken off the Board leaves its column
- conductor#124: The Secret Scan verifies the gitleaks download, Credo checks alias use and named processes, and the migrate check reads an ENTRYPOINT
- conductor#127: Every recorded cassette passes the secret filter, so no token or address reaches the repo
- conductor#132: Conductor answers at one fixed address on port 4010, whichever copy works now (the front door)
- conductor#133: A Card names a locked file only by its whole name, so a longer file name does not count
- conductor#135: Every law of Conductor's Core holds for any input, because property tests check each one and the testing guide says when to use each check
- conductor#141: The Deploy test "the Owner deletes the failed-commit file" passes on every run, so a red CI on it always means a real bug
- conductor#150: The Owner sees which harness features Conductor lacks, and picks the ones Conductor builds
- conductor#201: The Owner states a goal as an Epic Feature, and Conductor closes the Epic when the Epic test of its Scenarios passes
- conductor#208: Conductor reads and starts the Deploy of a Card's app through a Coolify Adapter, so a merged Card shows whether its app went live
- conductor#222: A refusal by the AI Coding Tool's own guard of a command that the Card names becomes a Wait for the TechLead, so it never stops the Card in silence
- conductor#234: The server of a copy writes its own rotating log through Erlang's logger, so rotate-log.sh goes away
- conductor#245: Every Saturday morning a Fable review reports on Conductor's code quality, legibility, goals and design, so the Owner reads one report instead of every PR
- conductor#248: The Owner approves the release screens as whole pages first, then their shared parts become Storybook components, so the landing page, the Progress page, the public board and the Controls page look like one product
- conductor#260: The Engineer gets each check its Card names as a task and the exact fix when one is missing, so each rule has its check and no Card waits on a gate
- conductor#271: The TechLead runs as its own Linux user, so it cannot sign a token or forge a line of the Owner
- conductor#272: The Owner proves itself on a Unix socket, so no local relay acts as the Owner
- conductor#273: The ClaudeCode Adapter reaches Engineers in the Engineer folder no more, once every Engineer runs as its Card's Linux user
- conductor#274: The Fresh Start of red CI names the red commit and its failed checks, so the Engineer never restarts blind while CI is red
- conductor#275: Each new Wait and Delay reaches the TechLead's session at once, so no Card waits on a person who does not know

## Layer 1

- conductor#13: Each time an Engineer takes WIP off, Conductor reminds it to bring the card, the design doc and the decision log up to date
- conductor#46: The Owner opens Conductor on port 4010 and sees the Code Conductor landing page, not the Phoenix default page
- conductor#68: The TechLead session restarts when its context fills, and the restart fires
- conductor#81: Each AI session, when it starts, restarts, is cleared or is compacted, gets its context: how to communicate, the guides, its tools and its task
- conductor#153: Dendral-Platform Cards run on Conductor, so a platform Card moves from Draft to merged with no harness step
- conductor#159: A developer or their agent builds a new Conductor Adapter from the docs alone, proven by a Hermes Agent Adapter for the Engineer and then the TechLead
- conductor#182: The Owner sees each Card's state, its time and the Delays on the Progress page, which replaces the Board labels
- conductor#203: The Owner sets how many Engineers run at one time on the Controls page, and a Card in Build waits its turn in Board order
- conductor#226: A reply to the Owner never holds a session path or a secret pattern, because a hook refuses it before it is sent

## Layer 2

- conductor#78: Communication in Conductor follows the communication style guide
- conductor#126: The tool policy closes the gaps of its first build: live grants at a session start, labels by id, and the time from the StateKeeper
- conductor#139: Four Fable passes give the Owner a reviewed design, where agents fail to follow it, and where the code deviates from it

## The longest chain

Dendral-Platform#738 --> conductor#81 --> conductor#78 (3 Cards)

## Cycles

None.
