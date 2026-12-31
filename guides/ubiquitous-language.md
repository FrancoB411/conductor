# Ubiquitous Language

## Purpose and Goals

> "All scenarios in plain words all the time in our vocabulary. No made up words." (the Owner, 2026-11-07)

This document defines the shared words for **Conductor**.

The Owner, the AI agents, the documentation, the Cards and the code all use these exact words.

When everyone uses the same words, people and AI agents avoid confusion.

The [decision log](../docs/decisions/README.md) holds why each term is as it is.

(checked by review: a new Actor or Thing name in the diff that is no term of this list)

---

## Rules

The rules for the ubiquitous language are in
[dendral/guides `ubiquitous-language.md`](https://git.dendral.net/dendral/guides/src/branch/master/ubiquitous-language.md). This file lists the words Conductor uses.

Never use "query" alone for an Ecto query.

(checked by review: the word "query" alone for an Ecto query in a guide, doc or comment)

Code and people act, and data does not. Data contains, is or has. The rule and its examples are in the
[communication style guide](https://git.dendral.net/dendral/guides/src/branch/master/communication-style-guide.md#use-the-ubiquitous-language)
(kept by `test/conductor/retired_words_test.exs`, for the guides, the prompts and AGENTS.md).

---

## Ubiquitous Language Terms

- **Conductor** (Actor): The app that moves Cards from Draft to Done. It reads the OutsideWorld through its Sensors, takes Commands and webhooks through its API, and acts on the OutsideWorld with Commands.

A standard computer-science term, such as webhook, query, storage, account, role or scope, needs no entry. The old decision records say "the reconcile"; reconcile (old records): the Poller pass.

### Outside world

- **OutsideWorld** (Thing): Everything that is not the Conductor: the Owner, the TechLead, the Engineers, the GitHost, the Clock, the AI Coding Tool, Coolify, Activepieces and the operating system.
- **GitHost** (Actor): Stores the repos, Cards, pull requests, CI results and the Board, and reports changes to them.
- **Board** (Thing): The project board in the GitHost. The Conductor moves each Card to the column of its Stage.
- **Clock** (Actor): Gives the time. The Clock Sensor reads it.
- **AI Coding Tool** (Actor): Runs one AI session, for example Claude Code, and sends its webhooks to the API, which hands them to the EngineerState Sensor. The AI Session Adapter (`Conductor.Adapters.AISession`) starts, tells, restarts and lists the AI sessions.

### The Owner and the AI sessions

- **Owner** (Actor): Sets goals, approves a Card by its move into Build, and merges an Irreversible Card.
- **Owner approval** (Thing): The Owner's move of a Card into Build, or the Owner's merge of an Irreversible Card ([Card Lifecycle](architecture/card-lifecycle.md#the-owners-two-approvals)).
- **TechLead** (Actor): An AI session that writes Cards, answers Engineers and fixes failed data. Conductor starts it through the AI Session Adapter, as it starts an Engineer, and restarts it from its hand-off.
- **Hand-off** (Thing): The file that the TechLead keeps current at each decision: its work in progress, its decisions and its next steps. The first prompt of its next session names it, and so does the start text after each `/clear` or compaction.
- **Engineer** (Actor): An AI session that builds one Card in its own workspace.
- **Subagent** (Actor): An AI session that the TechLead or an Engineer starts for one part of its task. Conductor gives it the communication style guide, the ubiquitous language guide and the section "Know the Why First" at its start.
- **Skill** (Thing): A folder of `skills/` in dendral/guides that teaches an AI session one task. Conductor copies each Skill into the session at its start ([Tool Policy](architecture/tool-policy.md#2-the-adapter)).
- **EngineerState Sensor** (Actor): The push Sensor that turns each hook of an AI session, which reaches the API, into a Fact. The StateKeeper keeps from those Facts whether each session is working, idle or asking ([Loop and State](architecture/loop-and-state.md#3-sensors)).
- **Capacity Sensor** (Actor): The pull Sensor that reads each capacity signal from the store of the machine metrics every 10 minutes.
- **CapacityHours Sensor** (Actor): The pull Sensor that reads the last 24 hours of the machines when the Progress page loads ([UI and Operations](architecture/ui-and-operations.md#the-section-capacity)).
- **MasterCI Sensor** (Actor): The pull Sensor that reads the CI result of the newest commits of master every 30 seconds.
- **CI Sensor** (Actor): The pull Sensor that reads the CI jobs of every repo of the organization every 10 minutes.
- **Working**, **Idle** and **Asking** (Thing): The state of an AI session from its hooks. Working: a prompt started a turn. Idle: the turn ended, and the session waits for a prompt, between turns. Asking: a dialog of the session waits on the Owner.
- **Waiting** (Thing): An idle or asking Engineer whose Card has an open Stop under its Time budget, a Wait.
- **Delayed** (Thing): An idle or asking Engineer whose Card has a Stop past its Time budget, a Delay.

### Boundary

- **Boundary** (Thing): The only ways into and out of the Conductor: the API, the Sensors and the Commands. [Boundary](architecture/boundary.md#the-rules) states its rules.
- **API** (Actor): Receives a Command or a query from the Owner, the TechLead or an Engineer, or a webhook from an outside system, and forwards authenticated messages to their receivers.
- **Authenticator** (Actor): Proves who a caller is inside the API, and refuses a caller it cannot prove.
- **Authorizer** (Actor): Answers whether a caller may run a Command or a query. Any module may ask it.
- **Sensor** (Actor): Brings each change of one outside tool to the StateKeeper as a Fact. [Modules](architecture/modules.md#1-conductorinputs-libconductorinputs) lists each Sensor.
- **MarkerReader** (Actor): The part of the GitHost Sensor that reads the marker comments that Conductor signed.
- **Engineer folder** (Thing): The folder that holds the clone of each Card. Conductor trusts each clone in it, not the folder: Claude Code looks for trust only up to the git root of the clone.
- **Adapter** (Actor): The only code that communicates with one external tool ([Modules](architecture/modules.md#7-conductoradapters-libconductoradapters)). An Adapter is named for what it serves: the AI Session Adapter serves every AI session, not one kind of session.

### Messages

- **Command** (Thing): A request to change something. The Owner, the TechLead or an Engineer sends a Command through the API, or the CommandPicker picks one. The Authorizer or the StateKeeper can refuse it.
- **Fact** (Thing): One value about a Card, for example its newest commit. A Sensor sends each Fact, and the StateKeeper records it.
- **Event** (Thing): The record that a Fact changed, for example `CiPassed`. The StateKeeper publishes and saves each Event with the Facts of its Card. No Actor can refuse an Event.

### Core

- **StateKeeper** (Actor): Receives every Fact and every allowed Command in one inbox, records the Facts of each Card, and publishes an Event when a Fact changes.
- **EventBus** (Actor): Sends each Event from the StateKeeper to its listeners ([Modules](architecture/modules.md#6-conductorruntime-libconductorruntime)).
- **CommandPicker** (Actor): Picks the next Commands from each Event ([Modules](architecture/modules.md#5-conductorcore-libconductorcore)).
- **ObanUniqueJob** (Actor): Runs each Command once for each fingerprint, and drops a repeat ([Signal Loop and State](architecture/loop-and-state.md#5-events-checks-and-commands)).
- **Fingerprint** (Thing): A value that names an input. There are two kinds. A Check's fingerprint names the Facts that the Check reads, so the StateKeeper reuses a saved result while they stay the same. A fix's fingerprint names the input of one fix Command, so ObanUniqueJob runs the Command once for each input ([Card Lifecycle](architecture/card-lifecycle.md#4-fixes)) (kept by `test/laws/command_picker_laws_test.exs` and `test/conductor/core/fingerprinter_test.exs`).
- **Fingerprinter** (Actor): Computes a Check's fingerprint from the Facts that the Check evaluates, and a fix's fingerprint from the name and the input params of its fix Command ([Modules](architecture/modules.md#5-conductorcore-libconductorcore)).

### Runtime

- **Poller** (Actor): Runs one job again and again at an interval, such as the read of the Board; one run is a Poller pass ([Modules](architecture/modules.md#6-conductorruntime-libconductorruntime)).
- **Start command** (Thing): `conductor start`, which starts the Conductor through the unit `conductor` of systemd. `make start` runs it too, and `conductor stop` stops the Conductor.
- **Setting** (Thing): A runtime value that the Owner saves through the API, such as the Engineer limit. Each reader reads the saved value at its next pass, so the Conductor does not restart. The Controls page shows each one ([UI and Operations](architecture/ui-and-operations.md#3-controls-and-token-tracking)).

### Card lifecycle

- **Card** (Thing): One piece of work. The TechLead writes it as a GitHost issue.
- **Card text** (Thing): The body of a Card's issue: its sections, such as its Story and the list of what it leaves out.
- **Card spec** (Thing): The Card text that the Check `SpecValid` validates. It has required sections, a Story and Reuse answers ([Validation and Review](architecture/validation-and-review.md#2-card-validation), `Conductor.Core.CardSpec`).
- **Comment** (Thing): A comment on a Card or on its pull request. The Owner, the TechLead, an Engineer and Conductor each write Comments; a marker such as `from=engineer` names the writer. The Engineer's PreToolUse hook adds `from=engineer` to each Comment that an Engineer writes with the Gitea tools, so Conductor tells an Engineer only of Comments by others (kept by `test/features/conductor_350_test.exs`).
- **Card state** (Thing): The Facts that the StateKeeper holds for a Card: its Card text, the Comments of the Owner and the TechLead, the results of its Checks and its CI result.
- **Input** (Thing): A change of the Card state that the Engineer must act on: a change of the Card text, or a new Comment of the Owner or the TechLead. The Engineer writes the Read-back itself, so a change of the Read-back is no Input. NotifyEngineer tells the Engineer of each Input once (kept by `test/conductor/core/notices_test.exs`).
- **Stage** (Thing): Where a Card is now: Draft, Build, Review or Done. [Card Lifecycle](architecture/card-lifecycle.md#2-stages) says what each Stage means.
- **Draft**, **Build**, **Review** and **Done** (Thing): The four Stages, in order.
- **Engineer limit** (Thing): The Setting that says how many Engineers run at one time. A Card in Build waits until fewer Engineers than the limit run, and the top waiting Card of the Build column gets the next Engineer. The limit follows the change failure rate ([Card Lifecycle](architecture/card-lifecycle.md#drafttobuild)).
- **Building** (Thing): The label on a Card in Build that has an Engineer. The Conductor sets it and never reads it ([Card Lifecycle](architecture/card-lifecycle.md#drafttobuild)).
- **Irreversible** (Thing): The label `change/irreversible` on a Card whose change cannot be undone. The org and each repo name it so, and Conductor reads it by that full scoped name only. The TechLead or the Owner sets it. The Owner merges such a Card ([Card Lifecycle](architecture/card-lifecycle.md#the-owners-two-approvals)).
- **Transition** (Thing): One move from a Stage to the next: DraftToBuild, BuildToReview and ReviewToDone, each with a list of Checks, cheapest first ([Card Lifecycle](architecture/card-lifecycle.md#3-transitions-and-checks)).
- **Epic** (Thing): A milestone of the GitHost whose description states a goal of the Owner as a Feature, in a `gherkin` block. The Scenarios of the Feature are its definition of done, and each Card in the milestone is a Card of the Epic. Conductor names it `<repo>#m<id>`. A milestone with no `gherkin` block is a plain milestone, and no Epic. Conductor does not move an Epic through the Stages: it closes the milestone when the merge of a Card of the Epic makes every Scenario pass ([Card Lifecycle](architecture/card-lifecycle.md#epic-done)).
- **Epic test** (Thing): The feature test that runs the Scenarios of an Epic's Feature, in the repo of each Card of the Epic. Its two files are named after the milestone. A Scenario that does not pass yet carries the `:gap` tag, and `mix test` leaves it out.
- **Walk** (Thing): The result of one pass of the StateKeeper through a Card's Transitions, in order: the Stage, the fix Command of the Check that stops the pass, and that fix's Fingerprint. The StateKeeper computes the Walk from the Facts, and never saves it ([Signal Loop and State](architecture/loop-and-state.md)).

### Checks

- **Check** (Thing): One test of one or more Facts, in the list of one Transition. The Conductor runs the test, records Pass, Fail or Wait, and posts the result on the Card's pull request as the commit status `conductor/<Check>`. For a review Check, the Conductor can also record a Score ([Card Lifecycle](architecture/card-lifecycle.md#3-transitions-and-checks)).
- **Check template** (Thing): What each Check module gives: its test of Facts, the Facts it reads, its fix Command, and whether it waits on outside work, such as the code review or the merge. The Conductor runs the Checks that only read Facts first ([Modules](architecture/modules.md#5-conductorcore-libconductorcore)).
- **Pass** (Thing): The result of a Check whose test holds.
- **Fail** (Thing): The result of a Check whose test does not hold, so a party must fix something.
- **Wait** (Thing): The result of a Check that does not pass only because outside work still runs, such as CI in the queue, a code review, or a merge. The walk stops at Wait as it stops at Fail, and the Conductor posts Wait as `pending`, never as `failure` ([Card Lifecycle](architecture/card-lifecycle.md#3-transitions-and-checks)).
- **Score** (Thing): A number from 1 to 10 that the Conductor gives a review. The Conductor always writes the reason for the Score ([Validation and Review](architecture/validation-and-review.md#5-code-review)).
- **Threshold** (Thing): The lowest Score for which the Conductor records Pass. When a review has no Threshold, the Conductor records Pass at any Score.
- The Checks: the tables of [Card Lifecycle](architecture/card-lifecycle.md#3-transitions-and-checks) define each one, and give their order: **MovedIntoBuild**, **NoBlockers**, **SpecValid**, **PullRequestOpen**, **NotDraft**, **CommitMatches**, **NoConflicts**, **ReviewNotFailed**, **EpicTestMatchesFeature**, **RequiredChecksReported**, **CIEnded**, **CIGreen**, **MasterCurrent**, **NoShortcuts**, **CodeReviewPassed**, **CommentAnswered**, **Reversible**, **PullRequestMerged** and **Shipped**. **Shipped** runs after the merge: it reads the smoke tests on the merge commit, and in its Expand step it only warns.
- **Off the Board** (Thing): A Card that the Owner removed from the Board. The Board Sensor sends a `Column` Fact of no column for it, and its work ends.
- **FailedCommits** (Thing): The Fact that lists the commits of a Card's pull request on which CI failed. The StateKeeper records it from the list that the GitHost Sensor reads from the commit statuses on Gitea.

### Commands

Each Command of the one list `Conductor.Core.CommandNames` is a term here. That list comes from the name that each Command module declares, not from a list written by hand; the term check fails the build on a Command or a Check with no term.

- **StartEngineer** (Thing): The Command that starts the Engineer of a Card in Build, once for each Card ([Card Lifecycle](architecture/card-lifecycle.md#buildtoreview)).
- **TellEngineer** (Thing): The Command that tells an Engineer that CI ended red on a commit of its Card's pull request. It is the fix of `CIGreen`, and the Engineer keeps its session ([Card Lifecycle](architecture/card-lifecycle.md#red-ci)).
- **NotifyEngineer** (Thing): The Command that tells the Engineer of a Card in Build of one new Input. It types one short notice into the Engineer's session, only between its turns, and the Engineer keeps its session ([Modules](architecture/modules.md#5-conductorcore-libconductorcore)).
- **Fresh Start** or **FreshStart** (Thing): The Command that clears an Engineer's session and gives it its first prompt again, on the same work ([Card Lifecycle](architecture/card-lifecycle.md#the-fresh-start)).
- **RestartEngineer** (Thing): The Command `restart_engineer` that the Owner or the TechLead sends to restart one Card's Engineer in its clone, and that may swap its model or its AI Coding Tool. The other Engineers keep running.
- **StartTechLead** (Thing): The Command that starts the TechLead when no session of it runs, with its newest hand-off, or with the introduction on a new install. `TECH_LEAD=off` turns it off.
- **RestartTechLead** (Thing): The Command `restart_tech_lead` that the TechLead or the Owner sends to restart the TechLead from a hand-off, and that may swap its model or its AI Coding Tool. It is for a change of model or tool, a stuck session, or the Owner's word, never for a full context.
- **PutInDraft** (Thing): The Command `put_in_draft` that the TechLead or the Owner sends to add a Card that is on no column of the Board to Draft, so the Owner sees a Card that the TechLead filed. PutInDraft refuses a Card whose text breaks a rule of the Card spec. A Card in another column stays there, and PutInDraft never takes a Card of another project (kept by `test/conductor/commands/put_in_draft_test.exs`).
- **LinkBlocker** and **UnlinkBlocker** (Things): The Commands `link_blocker` and `unlink_blocker` that the TechLead or the Owner sends to make a Card wait on another Card, its blocker, and to end that wait ([Card Lifecycle](architecture/card-lifecycle.md#drafttobuild)). Conductor writes the dependency on the Git host with its own token.
- **MoveIntoBuild** (Thing): The Command `move_into_build` that the TechLead sends to move a Card into Build on the Owner's grant line "move <repo>#<n> into Build". The move approves the Card as the Owner's own move on the Board does ([Card Lifecycle](architecture/card-lifecycle.md#the-owners-two-approvals)).
- **ApproveMerge** (Thing): The Command `approve_merge` that the TechLead sends on the Owner's grant line "merge <repo>#<n>". It writes the Owner's approval of the merge of an Irreversible Card on the Card, and Conductor then merges the Card in its turn ([Card Lifecycle](architecture/card-lifecycle.md#the-owners-two-approvals)).
- **TellTechLead** (Thing): The Command that types the TechLead's whole to-do list into the TechLead's session when Conductor adds to the list a new item that needs the TechLead to act, between turns. A quiet item, such as `ci-running`, types nothing: the TechLead reads it with `to_do` (kept by `test/features/conductor_446_test.exs`).
- **Stop Command** or **StopEngineer** (Thing): The Command `stop_engineer` that ends a Card's Engineer when the Card's work ended ([Card Lifecycle](architecture/card-lifecycle.md#the-end-of-an-engineer)).
- **MergePullRequest** (Thing): The Command that merges a Card's pull request at the commit that CI checked. It is the fix of `PullRequestMerged`.
- **UpdateBranch** (Thing): The Command that updates the branch of a Card's pull request from master. It is the fix of `NoConflicts` and `MasterCurrent`. A conflict goes to the Engineer as one line for each commit ([Card Lifecycle](architecture/card-lifecycle.md#4-fixes)).
- **ReviewCode** (Thing): The Command that runs the code review of the newest commit of a Card's pull request. It is the fix of `CodeReviewPassed` ([Validation and Review](architecture/validation-and-review.md#5-code-review)).
- **FindShortcuts** (Thing): The Command that searches the code for the shortcut tags that a Card fixes, and writes the tags that stay on the Card. It is the fix of `NoShortcuts` ([Validation and Review](architecture/validation-and-review.md#6-shortcut-tags)).
- **CloseEpic** (Thing): The Command that closes the milestone of an Epic, with one comment on the merged Card that names the merge, when the merge of a Card of the Epic makes every Scenario of the Epic test pass ([Card Lifecycle](architecture/card-lifecycle.md#epic-done)).
- **MoveCard** (Thing): The Command that moves a Card into the Board column of its Stage, forward only.
- **PostChecks** (Thing): The Command that posts the result of each Check that a walk ran on the newest commit of the Card's pull request, as one commit status `conductor/<Check>` for each Check ([Card Lifecycle](architecture/card-lifecycle.md#3-transitions-and-checks)).
- **ReportChange** (Thing): The Command that writes on a Card that an input the Owner approved changed. It also writes the Reason of a move back of the Card, as one comment.
- **ReportDelay** (Thing): The Command that sends the Owner one email that names one act of the Owner, through the Activepieces flow.
- **RedrawRoadmap** (Thing): The Command that writes the newly drawn roadmap graph to its file on its own branch.
- **WriteSettings** (Thing): The Command that writes the settings of the AI Coding Tool of one Engineer or the TechLead, from the tool policy and its live grants.

### Action log

- **Action log** (Thing): The list of Conductor's actions on one Card, oldest first. Each entry holds its time, its Command, its Reason and its result. ObanUniqueJob writes one entry for each run of a Command, the StateKeeper keeps the log, and the Owner and the TechLead read it with the query `action_log` ([Capacity](architecture/capacity.md#the-action-log)).
- **Reason** (Thing): One plain sentence that says why Conductor ran a Command, such as "Moved back to Build: the branch at commit c0ffee1 is behind master." The EventBus gives it from the Event that picked the Command, and the API gives it for a Command that a person sends.

### Stops

- **Stop** (Thing): One time a Card does not move: its Cause, start, end and who ended it.
- **Cause** (Thing): The reason of a Stop. The budget keys in config are the one list of Causes ([Card Lifecycle](architecture/card-lifecycle.md#stop-causes)). Since [conductor#492](https://git.dendral.net/dendral/conductor/issues/492) no Card state gives `no-reason`: a Card that no other Cause names waits on Conductor. Old Stops of `no-reason` keep its words and its pill. The Owner's to-do list also has the Cause `not-acknowledged`: a Wait that the TechLead did not see in time, with no Stop of its own and no budget key.
- **Conductor acts** (Thing): The state of a Card while a Command of Conductor that moves it is queued or runs, or while it waits on Conductor's next Command. The Card has no Stop, and its status pill folds to a dot that pulses. Past the acting budget it gets `conductor-error` ([conductor#492](https://git.dendral.net/dendral/conductor/issues/492)).
- **Background job** (Thing): A command that an Engineer runs in the background, such as its tests. An idle Engineer whose background job runs waits on that job, not on a person ([conductor#492](https://git.dendral.net/dendral/conductor/issues/492)).
- **Wait** (Thing): An open Stop under the Time budget of its Cause, such as `ci-running`. The TechLead's to-do list shows it, so the TechLead can end it before it becomes a Delay.
- **Delay** (Thing): A Stop past the Time budget of its Cause. The StateKeeper saves it once. A Delay of a Stop that the Owner ends alerts the Owner with one message, and the Progress page shows it on the Owner's to-do list until the Stop ends. Each other Delay stays on the TechLead's to-do list ([conductor#650](https://git.dendral.net/dendral/conductor/issues/650)). The message names who must act: the Owner, or the TechLead, or Conductor has a bug.
- **Ender** (Thing): The one Actor who ends a Stop: the Owner, the TechLead, or a machine that ends its wait by itself, CI, the Build queue, Conductor or the blocker. `Conductor.Core.Stops.Known.ender/2` names it, and only that Actor hears of the Stop ([conductor#650](https://git.dendral.net/dendral/conductor/issues/650)).
- **Owner step** (Thing): A step of a red CI job that only the Owner runs. The job's log names it in one line that starts with `OWNER STEP:`. When each failed job of a Card's newest commit names one, Conductor waits for the Owner (`owner-decision`), and sends the Engineer no prompt of red CI and no Fresh Start ([Card Lifecycle](architecture/card-lifecycle.md#red-ci), [conductor#674](https://git.dendral.net/dendral/conductor/issues/674)).
- **Question comment** (Thing): An Engineer's question to the TechLead: a Card comment that starts with `Question:`, after any HTML comments, which the Engineer's hook marks `from=engineer question`. While it is the newest comment on the Card, Conductor waits for the TechLead, and gives the Card a Stop with the Cause `tech-lead-decision`. An Engineer never asks in a dialog ([conductor#650](https://git.dendral.net/dendral/conductor/issues/650)).
- **Time budget** (Thing): How long a Stop of one Cause may last before it becomes a Delay. Config sets a fixed budget for each Cause; `session-not-ended`, `engineer-waiting` and `merge-waiting` have none, so they are never a Delay.
- **Build queue** (Thing): The Cards in `Build` that wait for an Engineer, in the Owner's Board order of the `Build` column. Conductor starts the Engineers of its top Cards while fewer Engineers than the limit run. Conductor gives each other Card a Stop with the Cause `engineer-waiting`, the pill "On deck", and its place: "next" or "2 ahead in the build queue" ([conductor#575](https://git.dendral.net/dendral/conductor/issues/575); [Card Lifecycle](architecture/card-lifecycle.md), "Which Card is next for an Engineer").
- **Second CI run** (Thing): The CI run of a green branch after Conductor updated it from master, before the merge. A Card that shares no code file with the new part of master needs none ([conductor#777](https://git.dendral.net/dendral/conductor/issues/777); [Card Lifecycle](architecture/card-lifecycle.md), "Which Card merges next").
- **Merge queue** (Thing): The green Cards of one repo whose branches are behind master and need the second CI run, in the Owner's Board order of the `Build` column. Conductor updates from master only the top Card of each repo's merge queue, one at a time. Conductor gives each other Card a Stop with the Cause `merge-waiting` ([conductor#548](https://git.dendral.net/dendral/conductor/issues/548); [Card Lifecycle](architecture/card-lifecycle.md), "Which Card merges next").
- **Merge budget** (Thing): How long a reversible pull request with green CI may wait for its merge before its `merge-not-run` Stop starts. Conductor sets it from the merges that Gitea holds, with the times that Gitea stamped on each green CI and each merge ([conductor#537](https://git.dendral.net/dendral/conductor/issues/537)). It is the 90th percentile of the time from green CI to merge of the last 100 merges of reversible pull requests. It is 10 minutes until 20 merges exist (kept by `test/features/conductor_94_test.exs` and `test/features/conductor_537_test.exs`). It is unknown after a restart until the Measures Sensor reads the merges (kept by `test/features/conductor_537_test.exs`). Only the Owner merges an irreversible Card, so its green pull request gets `owner-decision`, not a merge budget (kept by `test/features/conductor_94_test.exs`).
- **Punch list** (Thing): Each Cause of a Stop once, with the total time of its Stops, its count of Stops and its 3 longest Cards. It ranks each Cause by its total time, and an open Stop counts to now (kept by `test/features/conductor_94_test.exs` and `test/conductor/core/punch_list_test.exs`). The TechLead reads it with the query `punch_list` and names the hotspots to fix.
- **Refusal count** (Thing): How often one rule of the tool policy or of the reply scan refused or warned the sessions of one role on one day. The TechLead reads the counts with the query `refusals` ([Tool Policy](architecture/tool-policy.md#3-the-hook)).
- **To-do list** (Thing): The open Stops that need the Owner or the TechLead. The Owner's list contains only Delays, at most one for each Card, and each Wait that the TechLead did not see in time (`not-acknowledged`). The TechLead's list contains the Waits, the least time left first, and before them each capacity signal near or past its budget and each comment with a marker that Conductor did not sign (`unsigned-comment`). Conductor types the whole TechLead's list into the TechLead's session at each change, between turns. The TechLead's next turn reads it: an item is read when that turn starts and ends, and done when its Stop ends, never by a written marker.
- **Capacity signal** (Thing): One measure of how full a machine or a container is: its used memory, swap or disk, or the busy share of its processors. It is also one measure of CI: the run time of a CI job, the queue wait, or how long a job waits while the runner runs nothing.
- **Capacity budget** (Thing): The highest value that a capacity signal may have. Config holds one list, with one budget for each kind of signal, and the fixed budgets of CI jobs. Conductor warns the TechLead near it and past it ([UI and Operations](architecture/ui-and-operations.md#6-capacity-budgets)).
- **CI place** (Thing): One of the CI jobs that the CI runner can run at the same time. A job holds its place from its start to its end ([UI and Operations](architecture/ui-and-operations.md#the-section-capacity)).
- **CI catalog** (Thing): The list of every CI job with its run time, its queue wait and its budget ([UI and Operations](architecture/ui-and-operations.md#the-ci-budgets)).
- **Learned budget** (Thing): The Capacity budget of a CI job that has no fixed one in config. Conductor calculates it from the run time of the job in the last 7 days ([UI and Operations](architecture/ui-and-operations.md#the-ci-budgets)).

### Displays

- **Display** (Thing): A screen that shows the Owner what Conductor does. It subscribes to the EventBus first, then loads its snapshot through the queries, and sends no Command ([UI and Operations](architecture/ui-and-operations.md#2-displays-and-the-progress-page)).
- **Progress page** (Thing): The Display at `/progress`: the Owner's to-do list, the TechLead's to-do list, one Lane card for each active Engineer and for each Card of the Build queue, the Milestones panel, today's ten Performance measures by the hour ([conductor#581](https://git.dendral.net/dendral/conductor/issues/581)), and the section Capacity ([UI and Operations](architecture/ui-and-operations.md#the-section-capacity)).
- **Lane card** (Thing): One active Engineer on the Progress page: its Card, its state, its time in that state and the newest line of its Action log. A Card of the Build queue has a Lane card too, with the pill "On deck" and no line of an Action log ([conductor#575](https://git.dendral.net/dendral/conductor/issues/575)).
- **Pending** (Thing): An open Card in Build or Review that no Engineer works on, such as a Card that waits for a free Engineer. Its Graph card on the Progress page has a solid outline in the text color, so it looks different from a Card in Draft ([conductor#569](https://git.dendral.net/dendral/conductor/issues/569)).

### Performance measures

- **CI round** (Thing): The wait of a Card on the CI of one push: one `ci-running` Stop that CI ends. A Comment that the Engineer answers with no push starts no new round ([conductor#747](https://git.dendral.net/dendral/conductor/issues/747)). A Stop past "No CI started after" is no CI round, as no CI ran ([conductor#671](https://git.dendral.net/dendral/conductor/issues/671)).
- **Failed change** (Thing): A merge whose Deploy failed, whose copy a RollBack replaced, or whose merge commit is red. A merge is also a failed change when the next result of a CI job of master is red, such as the next nightly run. A merge with two of these results counts once ([conductor#671](https://git.dendral.net/dendral/conductor/issues/671)) (kept by `test/conductor/core/measures_test.exs`).
- **Performance measure** (Thing): A number that shows how fast or how reliably Conductor works. It covers one hour, one day or one ISO week of the Owner's time zone. Each measure has its goal, Speed or Reliability, and the Owner's target ([conductor#581](https://git.dendral.net/dendral/conductor/issues/581)). Each measure names one cause that the Owner can act on ([conductor#671](https://git.dendral.net/dendral/conductor/issues/671)). The Speed measures are six. Cards merged per hour has a target of 2 or more. Wait for an Engineer is the median time of a merged Card in the Build queue, with a target under 1 h. Build to merge is the median time from the first start of the Engineer to the merge, less each later wait in the Build queue, with a target under 2.5 h. CI rounds per Card has a target of 3 or fewer. Minutes per CI round is the p90 of the length of one round, with a target under 7 min. Page load is the p90 of the seconds of each background load of a page in its hour, with a target under 2 s ([conductor#611](https://git.dendral.net/dendral/conductor/issues/611)). The Reliability measures are four. Delays count only the Delays that the Owner ends, with a target of 0. Change failure rate is the share of merges that are a failed change, with a target under 15%. Owner messages per Card have a target under 1. Rule breaks per 100 sentences have a target under 2. Conductor counts one break for each sentence of more than 25 words, and one each time that a writer names a Card with no title. Conductor reads the replies of the TechLead, and the Card bodies and the comments of the TechLead and the Engineers ([conductor#596](https://git.dendral.net/dendral/conductor/issues/596)). Conductor counts with the code of the Stop hook: "The Stop hook and the measure use the same rules" (kept by `test/conductor/core/reply_scan_test.exs`). The StateKeeper computes today's measures at each read. It reads the merges and master's statuses in Gitea, the Stops, the Action log, the failed Deploys, today's page loads and the counts of each text. It saves the measures of each day and week. Nobody types a value. Each measure has the value that a hand count of the same data gives (kept by `test/conductor/core/measures_test.exs`). A measure with no data is not measured, never zero (kept by `test/conductor/core/measures_test.exs`). The Owner and the TechLead read the saved ones with the query `measures`.
- **Owner message** (Thing): A line that the Owner typed in the TechLead chat. Conductor reads only the lines that the Owner typed in the TechLead chat log, never tool output or file text (kept by `test/conductor/adapters/ai_session/claude_code/transcript_test.exs`).

### Conductor versions

- **Blue** and **Green** (Thing): The two copies of the Conductor. The Conductor runs on one copy and installs the next version on the other copy ([UI and Operations](architecture/ui-and-operations.md#4-blue-and-green-deploys-and-rollback)).
- **Deploy** (Thing): The step in which the Conductor starts the new version on the other copy, including its smoke test.
- **Standby** (Thing): The copy that a Deploy starts on a new master commit. It does no work until it holds the Lock.
- **Lock** (Thing): The file `~/conductor/lock/conductor.lock`. Only the copy that holds the Lock does the work.
- **RollBack** (Thing): The step in which the Conductor switches back to the old copy when the new version fails.

### Missing terms

A guide uses each word below, but no built part has it yet. The open Card that builds the part adds the term back.

- MISSING: Expand (the shared [changing-code guide](https://git.dendral.net/dendral/guides/src/branch/master/changing-code.md#expand-and-contract-for-a-new-check) defines it).
- MISSING: Contract (the shared [changing-code guide](https://git.dendral.net/dendral/guides/src/branch/master/changing-code.md#expand-and-contract-for-a-new-check) defines it).
