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
  conductor_59["conductor#59: Conductor writes each action that it takes, with its reason, into a log that the Owner and the TechLead read"]
  conductor_68["conductor#68: The TechLead session restarts when its context fills, and the restart fires"]
  conductor_70["conductor#70: A risk Check scores each Card, its Score picks the check list, and the Owner sees the Ready Cards ranked by hours saved per hour of build"]
  conductor_75["conductor#75: Every tmux call of the Engineer Adapter goes through one module, so a second AI Coding Tool reuses it"]
  conductor_78["conductor#78: Communication in Conductor follows the communication style guide"]
  conductor_81["conductor#81: Each AI session, when it starts, restarts, is cleared or is compacted, gets its context: how to communicate, the guides, its tools and its task"]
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
  conductor_135["conductor#135: Every law of Conductor's Core holds for any input, because property tests check each one and the testing guide says when to use each check"]
  conductor_137["conductor#137: Each law of Conductor's Core is written down, with the cheapest check that proves it"]
  conductor_138["conductor#138: Every design rule that is not built has a pending feature test that names its card, so the Owner burns the list down one card at a time"]
  conductor_139["conductor#139: Four Fable passes give the Owner a reviewed design, where agents fail to follow it, and where the code deviates from it"]
  conductor_141["conductor#141: The Deploy test #quot;the Owner deletes the failed-commit file#quot; passes on every run, so a red CI on it always means a real bug"]
  conductor_150["conductor#150: The Owner sees which harness features Conductor lacks, and picks the ones Conductor builds"]
  conductor_153["conductor#153: Dendral-Platform Cards run on Conductor, so a platform Card moves from Draft to merged with no harness step"]
  conductor_159["conductor#159: A developer or their agent builds a new Conductor Adapter from the docs alone, proven by a Hermes Agent Adapter for the Engineer and then the TechLead"]
  conductor_182["conductor#182: The Owner sees each Card's state, its time and the Delays on the Progress page, which replaces the Board labels"]
  conductor_193["conductor#193: An agent reads ReviewToDone as the five CheckSteps that are new in Review, with no copies of BuildToReview"]
  conductor_194["conductor#194: An agent reads one fix rule in Card Lifecycle: a fix runs once for each new input, and a Card that does not move is a Delay"]
  conductor_195["conductor#195: An agent reads a ubiquitous language of about 50 terms, each the name of a thing that Conductor has built"]
  conductor_196["conductor#196: Oban's jobs table has a stated bound and a remover, so it stays small after 1,000 Card runs"]
  conductor_198["conductor#198: Conductor holds the merge of a Card while a shortcut tag that the Card fixes stays in the code (the NoShortcuts CheckStep)"]
  conductor_199["conductor#199: Conductor validates a Card's spec before its Engineer starts, so no Engineer builds from a Card with a missing section or a broken Story (SpecValid)"]
  conductor_200["conductor#200: The TechLead gets a design review of a Card before Build, with each finding tagged blocking or advice and by its origin"]
  conductor_201["conductor#201: The Owner states a goal as an Epic Feature, and Conductor closes the Epic when the Epic test of its Scenarios passes"]
  conductor_202["conductor#202: The Owner sees the Building label only on a Card whose Engineer runs, because Conductor removes it whenever the Engineer stops"]
  conductor_203["conductor#203: The Owner sets how many Engineers run at one time on the Controls page, and a Card in Build waits its turn in Board order"]
  conductor_204["conductor#204: The Owner or the TechLead runs any CheckStep of a Card again with one Command, and each TechLead session knows the Command"]
  conductor_205["conductor#205: A slow or failing Sensor never holds up the other Sensors, and the Owner sees a Sensor that cannot read as unreachable"]
  conductor_207["conductor#207: The Owner gets each Delay alert as a message outside Gitea, sent through the Activepieces Adapter"]
  conductor_208["conductor#208: Conductor reads and starts the Deploy of a Card's app through a Coolify Adapter, so a merged Card shows whether its app went live"]
  conductor_209["conductor#209: The build fails on each break of a rule that the guides say a check keeps: term parity, Transition names, marker posts and the Clock's time"]
  conductor_210["conductor#210: Once a week the TechLead gets the list of code that the code review scored lowest, so the Owner can pick what to refactor"]
  conductor_211["conductor#211: Conductor switches back to the old copy when the new copy crashes after it takes the lock (RollBack)"]
  conductor_212["conductor#212: The Owner or the TechLead restarts one Card's Engineer, or swaps its model or its AI Coding Tool, while the other Engineers keep running"]
  conductor_213["conductor#213: The TechLead gets one message when a Deploy of Conductor fails, with the commit and the failed step"]
  conductor_214["conductor#214: A newer master commit stops a Deploy that is still running, so Conductor goes live on the newest commit with no wasted build"]
  conductor_215["conductor#215: Conductor starts by itself when the workstation boots, so no Card waits for a person to run make start"]
  conductor_216["conductor#216: Conductor reads each label by its scope name, such as type/, so a second Check that reads a label never mistakes one label for another"]
  conductor_217["conductor#217: An agent reads guides that name only built modules, describe the Clock as it runs, and use the Owner's goal and card names"]
  conductor_218["conductor#218: A new Command needs no Credo exception: one pattern exempts every module whose only job is to hold a list, and the limit stays 10"]
  conductor_219["conductor#219: An agent reads each guide's Owner rule and current rule in the guide itself, and finds the current decision record in the decision log"]
  conductor_222["conductor#222: A refusal by the AI Coding Tool's own guard of a command that the Card names becomes a Wait for the TechLead, so it never stops the Card in silence"]
  conductor_223["conductor#223: An Engineer's input box never holds a suggested prompt, so a stray Enter never sends a false TechLead message or a merge"]
  conductor_224["conductor#224: A red check on master gets one Card, and every Engineer in Build hears of it once, so no Engineer fixes master alone"]
  conductor_225["conductor#225: The TechLead's tool policy sends a command that can run longer than 30 seconds to the background, so the Owner always gets an answer"]
  conductor_226["conductor#226: A reply to the Owner never holds a session path or a secret pattern, because a hook refuses it before it is sent"]
  conductor_227["conductor#227: The build fails on a new shell script in Conductor, so each new step is Elixir unless the Owner lists the script"]
  conductor_121 --> conductor_13
  conductor_219 --> conductor_49
  conductor_57 --> conductor_49
  conductor_219 --> conductor_57
  conductor_121 --> conductor_68
  conductor_216 --> conductor_70
  Dendral_Platform_738 --> conductor_81
  conductor_219 --> conductor_117
  conductor_117 --> conductor_121
  conductor_193 --> conductor_122
  conductor_137 --> conductor_135
  conductor_159 --> conductor_139
  conductor_138 --> conductor_139
  conductor_150 --> conductor_153
  conductor_138 --> conductor_159
  Dendral_Platform_720 --> conductor_159
  conductor_194 --> conductor_195
  conductor_54 --> conductor_195
  conductor_219 --> conductor_198
  conductor_219 --> conductor_199
  conductor_219 --> conductor_200
  conductor_219 --> conductor_201
  conductor_219 --> conductor_202
  conductor_219 --> conductor_203
  conductor_219 --> conductor_204
  conductor_219 --> conductor_205
  conductor_219 --> conductor_207
  conductor_207 --> conductor_208
  conductor_219 --> conductor_209
  conductor_219 --> conductor_210
  conductor_219 --> conductor_211
  conductor_218 --> conductor_212
  conductor_219 --> conductor_215
  conductor_218 --> conductor_219
  conductor_217 --> conductor_219
  conductor_196 --> conductor_219
  conductor_195 --> conductor_219
  conductor_193 --> conductor_219
  classDef ready stroke-width:4px
  class Dendral_Platform_720,Dendral_Platform_738,conductor_46,conductor_51,conductor_54,conductor_59,conductor_75,conductor_78,conductor_94,conductor_107,conductor_114,conductor_115,conductor_123,conductor_124,conductor_126,conductor_127,conductor_132,conductor_133,conductor_137,conductor_138,conductor_141,conductor_150,conductor_182,conductor_193,conductor_194,conductor_196,conductor_213,conductor_214,conductor_216,conductor_217,conductor_218,conductor_222,conductor_223,conductor_224,conductor_225,conductor_226,conductor_227 ready
```

## Layer 0

- Dendral-Platform#720: The Owner runs Hermes on the workstation with its OpenRouter setup, rebuilt from the server's nightly backup
- Dendral-Platform#738: The tech lead's session start loads the newest dated hand-off, and the old state file tech-lead-now.md is retired
- conductor#46: The Owner opens Conductor on port 4010 and sees the Code Conductor landing page, not the Phoenix default page
- conductor#51: Future design card: the Owner sees every decision record of a repo, with the Card and pull request that made it
- conductor#54: The Owner sees each Check of a Card on its pull request, and the build keeps the old words CheckStep, Runner and Observer out of Conductor
- conductor#59: Conductor writes each action that it takes, with its reason, into a log that the Owner and the TechLead read
- conductor#75: Every tmux call of the Engineer Adapter goes through one module, so a second AI Coding Tool reuses it
- conductor#78: Communication in Conductor follows the communication style guide
- conductor#94: The TechLead reads the Punch list of Stops through the API, and Conductor sets the merge time budget from its own merge history
- conductor#107: Each Card's Engineer runs as its own Linux user, so no Engineer can read or forge another Card's token
- conductor#114: A merge that changes Conductor's Erlang or Elixir version goes live on the new version, with no restart by hand
- conductor#115: Conductor reads all its settings from its own .env, named in .env.example, so anyone can run it with no Dendral setup
- conductor#123: The Board Sensor reads the Board with few Gitea calls, and a Card taken off the Board leaves its column
- conductor#124: The Secret Scan verifies the gitleaks download, Credo checks alias use and named processes, and the migrate check reads an ENTRYPOINT
- conductor#126: The tool policy closes the gaps of its first build: live grants at a session start, labels by id, and the time from the StateKeeper
- conductor#127: Every recorded cassette passes the secret filter, so no token or address reaches the repo
- conductor#132: Conductor answers at one fixed address on port 4010, whichever copy works now (the front door)
- conductor#133: A Card names a locked file only by its whole name, so a longer file name does not count
- conductor#137: Each law of Conductor's Core is written down, with the cheapest check that proves it
- conductor#138: Every design rule that is not built has a pending feature test that names its card, so the Owner burns the list down one card at a time
- conductor#141: The Deploy test "the Owner deletes the failed-commit file" passes on every run, so a red CI on it always means a real bug
- conductor#150: The Owner sees which harness features Conductor lacks, and picks the ones Conductor builds
- conductor#182: The Owner sees each Card's state, its time and the Delays on the Progress page, which replaces the Board labels
- conductor#193: An agent reads ReviewToDone as the five CheckSteps that are new in Review, with no copies of BuildToReview
- conductor#194: An agent reads one fix rule in Card Lifecycle: a fix runs once for each new input, and a Card that does not move is a Delay
- conductor#196: Oban's jobs table has a stated bound and a remover, so it stays small after 1,000 Card runs
- conductor#213: The TechLead gets one message when a Deploy of Conductor fails, with the commit and the failed step
- conductor#214: A newer master commit stops a Deploy that is still running, so Conductor goes live on the newest commit with no wasted build
- conductor#216: Conductor reads each label by its scope name, such as type/, so a second Check that reads a label never mistakes one label for another
- conductor#217: An agent reads guides that name only built modules, describe the Clock as it runs, and use the Owner's goal and card names
- conductor#218: A new Command needs no Credo exception: one pattern exempts every module whose only job is to hold a list, and the limit stays 10
- conductor#222: A refusal by the AI Coding Tool's own guard of a command that the Card names becomes a Wait for the TechLead, so it never stops the Card in silence
- conductor#223: An Engineer's input box never holds a suggested prompt, so a stray Enter never sends a false TechLead message or a merge
- conductor#224: A red check on master gets one Card, and every Engineer in Build hears of it once, so no Engineer fixes master alone
- conductor#225: The TechLead's tool policy sends a command that can run longer than 30 seconds to the background, so the Owner always gets an answer
- conductor#226: A reply to the Owner never holds a session path or a secret pattern, because a hook refuses it before it is sent
- conductor#227: The build fails on a new shell script in Conductor, so each new step is Elixir unless the Owner lists the script

## Layer 1

- conductor#70: A risk Check scores each Card, its Score picks the check list, and the Owner sees the Ready Cards ranked by hours saved per hour of build
- conductor#81: Each AI session, when it starts, restarts, is cleared or is compacted, gets its context: how to communicate, the guides, its tools and its task
- conductor#122: Each Transition runs every CheckStep of card-lifecycle.md, so a Card moves only when the design says it may
- conductor#135: Every law of Conductor's Core holds for any input, because property tests check each one and the testing guide says when to use each check
- conductor#153: Dendral-Platform Cards run on Conductor, so a platform Card moves from Draft to merged with no harness step
- conductor#159: A developer or their agent builds a new Conductor Adapter from the docs alone, proven by a Hermes Agent Adapter for the Engineer and then the TechLead
- conductor#195: An agent reads a ubiquitous language of about 50 terms, each the name of a thing that Conductor has built
- conductor#212: The Owner or the TechLead restarts one Card's Engineer, or swaps its model or its AI Coding Tool, while the other Engineers keep running

## Layer 2

- conductor#139: Four Fable passes give the Owner a reviewed design, where agents fail to follow it, and where the code deviates from it
- conductor#219: An agent reads each guide's Owner rule and current rule in the guide itself, and finds the current decision record in the decision log

## Layer 3

- conductor#57: The Engineer always works from the latest Card state, without a reminder or a prompt
- conductor#117: When an Engineer session ends, Conductor records its exit and its token counts, even after a crash
- conductor#198: Conductor holds the merge of a Card while a shortcut tag that the Card fixes stays in the code (the NoShortcuts CheckStep)
- conductor#199: Conductor validates a Card's spec before its Engineer starts, so no Engineer builds from a Card with a missing section or a broken Story (SpecValid)
- conductor#200: The TechLead gets a design review of a Card before Build, with each finding tagged blocking or advice and by its origin
- conductor#201: The Owner states a goal as an Epic Feature, and Conductor closes the Epic when the Epic test of its Scenarios passes
- conductor#202: The Owner sees the Building label only on a Card whose Engineer runs, because Conductor removes it whenever the Engineer stops
- conductor#203: The Owner sets how many Engineers run at one time on the Controls page, and a Card in Build waits its turn in Board order
- conductor#204: The Owner or the TechLead runs any CheckStep of a Card again with one Command, and each TechLead session knows the Command
- conductor#205: A slow or failing Sensor never holds up the other Sensors, and the Owner sees a Sensor that cannot read as unreachable
- conductor#207: The Owner gets each Delay alert as a message outside Gitea, sent through the Activepieces Adapter
- conductor#209: The build fails on each break of a rule that the guides say a check keeps: term parity, Transition names, marker posts and the Clock's time
- conductor#210: Once a week the TechLead gets the list of code that the code review scored lowest, so the Owner can pick what to refactor
- conductor#211: Conductor switches back to the old copy when the new copy crashes after it takes the lock (RollBack)
- conductor#215: Conductor starts by itself when the workstation boots, so no Card waits for a person to run make start

## Layer 4

- conductor#49: A Command whose check fails tries to pass it; Conductor stops a Card only for a decision a person must make
- conductor#121: Conductor knows from the Engineer's hooks if it is working, idle or asking, with no state file (the EngineerState Sensor)
- conductor#208: Conductor reads and starts the Deploy of a Card's app through a Coolify Adapter, so a merged Card shows whether its app went live

## Layer 5

- conductor#13: Each time an Engineer takes WIP off, Conductor reminds it to bring the card, the design doc and the decision log up to date
- conductor#68: The TechLead session restarts when its context fills, and the restart fires

## The longest chain

conductor#54 --> conductor#195 --> conductor#219 --> conductor#117 --> conductor#121 --> conductor#13 (6 Cards)

## Cycles

None.
