# Ubiquitous Language

## Purpose

This document defines the shared words for **Conductor**.

The Owner, the AI agents, the documentation, the Cards and the code all use these exact words.

When everyone uses the same words, people and AI agents avoid confusion.

---

## Rules

The rules for the ubiquitous language are in
[dendral/guides `ubiquitous-language.md`](http://127.0.0.1:3000/dendral/guides/src/branch/master/ubiquitous-language.md). This file lists the words Conductor uses.

---

## Ubiquitous Language Terms

### Conductor

- **Target design** (Thing): What the code will be, as `guides/architecture/modules.md` and `boundary.md` describe it. Where today's code differs, the difference is a gap.
- **Gap** (Thing): A difference between today's code and the target design. A test tagged `:gap` records it, and fails until a Card fixes the gap. `mix test` skips each gap test; `mix harness.gap_report` runs them, prints each failure and passes.
- **Conductor** (Actor): The app that moves Cards from Draft to Done. It reads the OutsideWorld through its Sensors, takes Commands, Queries and webhooks through its API, and acts on the OutsideWorld with Commands.

### Outside world

- **OutsideWorld** (Thing): Everything that is not the Conductor: the Roles, the GitHost, the Clock, the AI Coding Tool, Coolify, Activepieces and the operating system.
- **GitHost** (Actor): Stores the repos, Cards, pull requests, CI results and the Board, and reports changes to them.
- **Board** (Thing): The project board in the GitHost. The Conductor moves each Card to the column of its Stage.
- **Clock** (Actor): Gives the time. The Clock Sensor reads it.
- **AI Coding Tool** (Actor): Runs one AI session, for example Claude Code, and sends its webhooks to the API, which hands them to the EngineerState Sensor.

### Roles

- **Account**, **Role**, **Scope** (Things): see [Security and Policy](architecture/security-and-policy.md#2-authentication-and-authorization).
- **Owner** (Actor): Sets goals, approves a Card by its move into Build, and merges an Irreversible Card.
- **Owner approval** (Thing): The Owner's move of a Card into Build, or the Owner's merge of an Irreversible Card ([Card Lifecycle](architecture/card-lifecycle.md#the-owners-two-approvals)).
- **TechLead** (Actor): An AI session that writes Cards, answers Engineers and fixes failed data.
- **Engineer** (Actor): An AI session that builds one Card in its own workspace.

### Boundary

- **Boundary** (Thing): The only ways into and out of the Conductor: the API, the pull Sensors and the Commands. [Boundary](architecture/boundary.md#the-rules) states its rules.
- **API** (Actor): Receives a Command or a Query from a Role, or a webhook from an outside system, and forwards authenticated messages to their receivers.
- **Authenticator** (Actor): Proves who a caller is inside the API, and refuses a caller it cannot prove.
- **Authorizer** (Actor): Answers whether a Role may run a Command or a Query. Any module may ask it.
- **Sensor** (Actor): Brings each change of one outside tool to the StateKeeper as a Fact. [Modules](architecture/modules.md#1-conductorinputs-libconductorinputs) lists each Sensor.
- **Pull Sensor** (Thing): A Sensor that reads one outside tool through an Adapter: GitHost, Board, Clock, Engineers, TokenCounter and Goals.
- **Push Sensor** (Thing): A Sensor that sits behind the API, and receives only the webhooks that the API hands it: EngineerState.
- **MarkerReader** (Actor): The part of the GitHost Sensor that reads marker comments.
- **TokenSigner** (Actor): Signs and checks the engineer token and the TechLead token from the root secret.
- **RootSecretKeeper** (Actor): Keeps the root secret in its file when no `SECRET_KEY_BASE` is set, so every token stays valid after a restart.
- **TechLeadTokenWriter** (Actor): Writes a new TechLead token into the TechLead's home at start and once a day.
- **Sidebar** (Thing): The list of Remote Control sessions in the Claude desktop app, where the Owner sees each Engineer ([ADR 0013](../docs/decisions/0013-engineer-remote-control.md)).
- **Engineer folder** (Thing): The folder that holds the clone of each Card. Conductor trusts each clone in it, not the folder: Claude Code looks for trust only up to the git root of the clone.
- **EngineerUser** (Thing): The Linux user of an Engineer, and the list of those users. Every module that needs it reads it here.
- **Adapter** (Actor): The only code that communicates with one external tool ([Modules](architecture/modules.md#7-conductoradapters-libconductoradapters)).
- **EngineerState** (Actor): The push Sensor that receives the webhooks of the AI Coding Tool, only through the API.
- **TokenCounter** (Actor): The Sensor that reads token use ([UI and Operations](architecture/ui-and-operations.md#3-controls-and-token-tracking)).

### Messages

- **Command** (Thing): A request to change something. A Role sends a Command through the API, or the CommandPicker picks one. The Authorizer or the StateKeeper can refuse it.
- **Webhook** (Thing): An HTTP request that an outside system sends when something happens, for example the AI Coding Tool when an Engineer's turn ends. It enters only through the API.
- **Query** (Thing): A request to read data. A Role sends a Query through the API, or a module sends a Query to the StateKeeper. The StateKeeper answers the Query and changes nothing. Never use "query" alone for an Ecto query.
- **Fact** (Thing): One value about a Card, for example its newest commit. A Sensor sends each Fact, and the StateKeeper records it.
- **Event** (Thing): The record that a Fact changed, for example `CiPassed`. The StateKeeper publishes and saves each Event with the Facts of its Card. No Actor can refuse an Event.

### Core

- **StateKeeper** (Actor): Receives every Fact and every allowed Command in one inbox, records the Facts of each Card, and publishes an Event when a Fact changes.
- **Update** (Thing): One change that a Sensor sends to the StateKeeper.
- **EventBus** (Actor): Sends each Event from the StateKeeper to its listeners ([Modules](architecture/modules.md#6-conductorruntime-libconductorruntime)).
- **Displays** (Actor): Show Events to the Owner, and send the Owner's Commands to the API.
- **CommandPicker** (Actor): Picks the next Commands from each Event ([Modules](architecture/modules.md#5-conductorcore-libconductorcore)).
- **ObanUniqueJob** (Actor): Runs each Command once for each fingerprint, and drops a repeat ([Signal Loop and State](architecture/loop-and-state.md#5-events-decisions-and-commands)).
- **Dropped** (Thing): A repeat Command that ObanUniqueJob did not run.
- **Rules** (Thing): The Stages, Transitions and Checks of a Card's lifecycle, which the Rules module loads ([Modules](architecture/modules.md#4-conductorconfig-libconductorconfig)).
- **Settings** (Thing): The runtime values of the Conductor, such as the values that the Owner saves on the Controls page ([Modules](architecture/modules.md#4-conductorconfig-libconductorconfig)).
- **Fingerprint** (Thing): The value that names the input of one fix Command, so ObanUniqueJob runs the Command once for each input. The Fingerprinter makes it from every Fact that the Check of the fix reads. Two fix Commands are the exceptions. The fingerprint of StartEngineer is the Card, so StartEngineer starts the Engineer once for each Card. The fingerprint of TellEngineer is the newest commit, so TellEngineer tells the Engineer once for each red commit.
- **Fingerprinter** (Actor): Computes the fingerprint of the inputs that a Check evaluates ([Modules](architecture/modules.md#5-conductorcore-libconductorcore)).
- **Decision** (Thing): A Check, or the pick of a Command with the Command's text.
- **FactReader** (Actor): The one module through which a Decision written in Elixir reads the Facts of a Card. It gives each value, or `unknown` when no Sensor has reported the Fact, and it records each Fact name, value and version that the Decision read.
- **Helpers** (Thing): The pure shared functions of the core ([Modules](architecture/modules.md#5-conductorcore-libconductorcore)).

### Runtime

- **Poller** (Actor): Runs the board reconcile every 10 s, only where `BOARD_POLLER_ENABLED=true`. One copy of Conductor only runs it at a time.
- **Start command** (Thing): `make start`. It starts the copy Blue in the `tmux` session `conductor`, with the Poller on, and stops no other session. When a copy holds the Lock, it starts nothing ([ADR 0009](../docs/decisions/0009-start-command.md), [ADR 0028](../docs/decisions/0028-blue-green-deploy.md)).
- **Storage** (Thing): The SQLite database, `Repo`, and state files ([Modules](architecture/modules.md#6-conductorruntime-libconductorruntime)).
- **Telemetry** (Actor): Measures how long each Transition, Command, and Check that waits on outside work takes, and records its result ([Modules](architecture/modules.md#6-conductorruntime-libconductorruntime)).

### Card lifecycle

- **Card** (Thing): One piece of work. The TechLead writes it as a GitHost issue.
- **Card spec** (Thing): The parts of a Card that the Conductor validates before an Engineer builds the Card ([Validation and Review](architecture/validation-and-review.md#2-card-validation)).
- **Stage** (Thing): Where a Card is now: Draft, Build, Review or Done. [Card Lifecycle](architecture/card-lifecycle.md#2-stages) says what each Stage means.
- **Draft**, **Build**, **Review** and **Done** (Thing): The four Stages, in order.
- **Building** (Thing): The label on a Card in Build that has an Engineer. The Conductor sets it and never reads it ([Card Lifecycle](architecture/card-lifecycle.md#drafttobuild)).
- **Irreversible** (Thing): The label `change/irreversible` on a Card whose change cannot be undone. The org and each repo name it so, and Conductor reads it by that full scoped name only. The TechLead or the Owner sets it. The Owner merges such a Card ([Card Lifecycle](architecture/card-lifecycle.md#the-owners-two-approvals)).
- **Transition** (Thing): One move from a Stage to the next: DraftToBuild, BuildToReview and ReviewToDone, each with a list of Checks, cheapest first ([Card Lifecycle](architecture/card-lifecycle.md#3-transitions-and-checks)).
- **Walk** (Thing): The result of one pass of the StateKeeper through a Card's Transitions, in order: the Stage, the fix Command of the Check that stops the pass, and that fix's Fingerprint. The StateKeeper computes the Walk from the Facts, and never saves it ([Signal Loop and State](architecture/loop-and-state.md)).
- **Epic** (Thing): A Card that the Conductor does not move through the Stages. It states its goal as a Feature ([Card Lifecycle](architecture/card-lifecycle.md#epic-done)).
- **Epic test** (Thing): The feature test of an Epic's Scenarios, in the Epic's repo (`features/epics/<repo>-epic-<n>-<name>.feature` and `test/features/epics/<repo>_epic_<n>_<name>_test.exs`). Each step calls a check that already exists. It is a Gap test until every Scenario passes.

### Checks

- **Check** (Thing): One test of one or more Facts, in the list of one Transition. The Conductor runs the test, records Pass or Fail, and posts the result on the Card's pull request as the commit status `conductor/<Check>`. For a review Check, the Conductor can also record a Score ([Card Lifecycle](architecture/card-lifecycle.md#3-transitions-and-checks)).
- **Check template** (Thing): What each Check module gives: its test of Facts, the Facts it reads, its fix Command, and whether it waits on outside work, such as the code review or the merge. The Conductor runs the Checks that only read Facts first ([Modules](architecture/modules.md#5-conductorcore-libconductorcore)).
- **Pass** (Thing): The result of a Check whose test holds.
- **Fail** (Thing): The result of a Check whose test does not hold.
- **Score** (Thing): A number from 1 to 10 that the Conductor gives a review. The Conductor always writes the reason for the Score ([Validation and Review](architecture/validation-and-review.md#5-code-review)).
- **Threshold** (Thing): The lowest Score for which the Conductor records Pass. When a review has no Threshold, the Conductor records Pass at any Score.
- **Next Step** (Thing): The Check after a Pass, or the next Stage after the last Check gives Pass.
- **MovedIntoBuild**, **NoBlockers**, **SpecValid**, **PullRequestOpen**, **NotDraft**, **CommitMatches**, **NoConflicts**, **ReviewNotFailed**, **EpicTestMatchesFeature**, **RequiredChecksReported**, **CIEnded**, **CIGreen**, **NotHeld**, **MasterCurrent**, **NoShortcuts**, **CodeReviewPassed**, **Reversible** and **PullRequestMerged** (Thing): The Checks of the three Transitions. The tables of [Card Lifecycle](architecture/card-lifecycle.md#3-transitions-and-checks) give the order and what the Conductor verifies for each.
- **Fresh Start** or **FreshStart** (Thing): The Command that clears an Engineer's session and gives it its first prompt again, on the same work ([Card Lifecycle](architecture/card-lifecycle.md#the-fresh-start)).
- **TellEngineer** (Thing): The Command that tells an Engineer that CI ended red on a commit of its Card's pull request. It is the fix of `CIGreen`, and the Engineer keeps its session ([Card Lifecycle](architecture/card-lifecycle.md#red-ci)).
- **Stop Command** or **StopEngineer** (Thing): The Command `stop_engineer` that ends a Card's Engineer when the Card's work ended: the Card got to Done, or the Owner took it off the Board. The Engineer Adapter types `/exit` first, and removes the Card's clone when the clone holds no work that is not pushed ([Card Lifecycle](architecture/card-lifecycle.md#the-end-of-an-engineer)).
- **Off the Board** (Thing): A Card that the Owner removed from the Board. The Board Sensor sends a `Column` Fact of no column for it, and its work ends.
- **FailedCommits** (Thing): The Fact that lists the commits of a Card's pull request on which CI failed. The StateKeeper records it from the pull request.

### Commands

Each Command of the one list `Conductor.Core.CommandNames` is a term here; the term check fails the build on a Command or a Check with no term. TellEngineer, the Fresh Start and the Stop Command are under [Checks](#checks).

- **StartEngineer** (Thing): The Command that starts the Engineer of a Card in Build, once for each Card ([Card Lifecycle](architecture/card-lifecycle.md#buildtoreview)).
- **MergePullRequest** (Thing): The Command that merges a Card's pull request at the commit that CI checked. It is the fix of `PullRequestMerged`.
- **ReviewCode** (Thing): The Command that runs the code review of the newest commit of a Card's pull request. It is the fix of `CodeReviewPassed` ([Validation and Review](architecture/validation-and-review.md#5-code-review)).
- **MoveCard** (Thing): The Command that moves a Card into the Board column of its Stage, forward only.
- **PostChecks** (Thing): The Command that posts the result of each Check that a walk ran on the newest commit of the Card's pull request, as one commit status `conductor/<Check>` for each Check ([Card Lifecycle](architecture/card-lifecycle.md#3-transitions-and-checks)).
- **ReportChange** (Thing): The Command that writes on a Card that an input the Owner approved changed.
- **ShowState** (Thing): The Command that puts the Now label on a Card.
- **ReportDelay** (Thing): The Command that adds the `Delay` label to a Card and writes its one comment.
- **RedrawRoadmap** (Thing): The Command that writes the newly drawn roadmap graph to its file on its own branch.
- **WriteSettings** (Thing): The Command that writes the settings of the AI Coding Tool of one Account, from the tool policy and its live grants.

### Engineer status

- **Waiting** (Thing): An Engineer whose turn ended while it waits on something: a shell command run through the wrapper, a subagent, or an Event.
- **Delayed** (Thing): An Engineer whose turn ended while it waits on nothing, and whose Card is not closed.
- **Stop** (Thing): One time a Card does not move: its Cause, start, end and who ended it ([decision 0026](../docs/decisions/0026-record-stops-before-checks.md)).
- **Cause** (Thing): Why a Card stops: `owner-decision`, `ci-running`, `ci-failed`, `merge-not-run`, `session-not-ended`, `conductor-error` or `no-reason`.
- **state line** (Thing): One line with the newest hook of an Engineer. The Engineers Sensor reads it.
- **Wait** (Thing): An open Stop under the Time budget of its Cause, such as `ci-running`. The TechLead's to-do list shows it, so the TechLead can end it before it becomes a Delay.
- **Delay** (Thing): A Stop past the Time budget of its Cause. The StateKeeper saves it once, and Conductor alerts the Owner with the `Delay` label and one comment. Each Delay means that the Owner must act, or that Conductor has a bug ([the decision](../docs/decisions/20261204204344-a-delay-starts-one-alert.md)).
- **Time budget** (Thing): How long a Stop of one Cause may last before it becomes a Delay. Each Cause has a fixed budget for now; `session-not-ended` has none, so it is never a Delay.
- **To-do list** (Thing): The open Stops that need one Role. The Owner's list holds only Delays, at most one for each Card. The TechLead's list holds the Waits, the least time left first.
- **Now label** (Thing): The label `Now: <state>` that shows on a Card what it is doing, such as `Now: waiting on CI`. Conductor puts it when a Stop has lasted 2 minutes, and puts `Now: working` when the Stop ends.
- **Wake Command** (Thing): The one Command that wakes an Engineer: it types the fixed line "Why did you stop?" into the Engineer's AI Coding Tool. The Conductor runs it when an Engineer becomes Delayed; the Owner and the TechLead run it with `mix harness.call wake`.
- **Delivered** (Thing): The EngineerState Sensor received the Wake Command's line as the Engineer's next prompt, within 30 seconds of the wake.

### Conductor versions

- **Blue** and **Green** (Thing): The two copies of the Conductor. The Conductor runs on one copy and installs the next version on the other copy ([UI and Operations](architecture/ui-and-operations.md#4-blue-and-green-deploys-and-rollback)).
- **Deploy** (Thing): The step in which the Conductor starts the new version on the other copy, including its smoke test.
- **Standby** (Thing): The copy that a Deploy starts on a new master commit. It does no work until it holds the Lock.
- **Lock** (Thing): The file `~/conductor/lock/conductor.lock`. Only the copy that holds the Lock does the work.
- **RollBack** (Thing): The step in which the Conductor switches back to the old copy when the new version fails.

### Breaking changes

- **Expand** (Thing): The first of the two Cards of a breaking change ([Changing Code](architecture/changing-code.md#when-conductor-needs-two-cards)).
- **Contract** (Thing): The second Card of a breaking change ([Changing Code](architecture/changing-code.md#when-conductor-needs-two-cards)).
- **Warning** (Thing): The result of a new Check in its Expand Card, posted instead of a Fail ([Changing Code](architecture/changing-code.md#applying-expand-and-contract-to-new-checks)).
