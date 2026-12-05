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

- **Conductor** (Actor): The app that moves Cards from Draft to Done. It reads the OutsideWorld through its Sensors, takes Commands through its API, and acts on the OutsideWorld with Commands.

A standard computer-science term, such as webhook, query, storage, account, role or scope, needs no entry. Never use "query" alone for an Ecto query.

### Outside world

- **OutsideWorld** (Thing): Everything that is not the Conductor: the Owner, the TechLead, the Engineers, the GitHost, the Clock, the AI Coding Tool, Coolify, Activepieces and the operating system.
- **GitHost** (Actor): Stores the repos, Cards, pull requests, CI results and the Board, and reports changes to them.
- **Board** (Thing): The project board in the GitHost. The Conductor moves each Card to the column of its Stage.
- **Clock** (Actor): Gives the time. The Clock Sensor reads it.
- **AI Coding Tool** (Actor): Runs one AI session, for example Claude Code, and sends its webhooks to the API.

### Roles

- **Owner** (Actor): Sets goals, approves a Card by its move into Build, and merges an Irreversible Card ([Card Lifecycle](architecture/card-lifecycle.md#the-owners-two-approvals)).
- **TechLead** (Actor): An AI session that writes Cards, answers Engineers and fixes failed data.
- **Engineer** (Actor): An AI session that builds one Card in its own workspace.

### Boundary

- **Boundary** (Thing): The only ways into and out of the Conductor: the API, the Sensors and the Commands. [Boundary](architecture/boundary.md#the-rules) states its rules.
- **API** (Actor): Receives a Command or a query from the Owner, the TechLead or an Engineer, or a webhook from an outside system, and forwards authenticated messages to their receivers.
- **Authenticator** (Actor): Proves who a caller is inside the API, and refuses a caller it cannot prove.
- **Authorizer** (Actor): Answers whether a caller may run a Command or a query. Any module may ask it.
- **Sensor** (Actor): Brings each change of one outside tool to the StateKeeper as a Fact. [Modules](architecture/modules.md#1-conductorinputs-libconductorinputs) lists each Sensor.
- **EngineerState** (Actor): The Sensor that receives the webhooks of the AI Coding Tool, only through the API ([card 121](http://127.0.0.1:3000/dendral/conductor/issues/121) builds it).
- **Adapter** (Actor): The only code that communicates with one external tool ([Modules](architecture/modules.md#7-conductoradapters-libconductoradapters)).
- **Sidebar** (Thing): The list of Remote Control sessions in the Claude desktop app, where the Owner sees each Engineer ([ADR 0013](../docs/decisions/0013-engineer-remote-control.md)).
- **Engineer folder** (Thing): The folder that holds the clone of each Card ([ADR 0010](../docs/decisions/0010-engineer-folder-trust.md)).

### Messages

- **Command** (Thing): A request to change something. The Owner, the TechLead or an Engineer sends a Command through the API, or the CommandPicker picks one. The Authorizer or the StateKeeper can refuse it.
- **Fact** (Thing): One value about a Card, for example its newest commit. A Sensor sends each Fact, and the StateKeeper records it.
- **Event** (Thing): The record that a Fact changed, for example `CiPassed`. The StateKeeper publishes and saves each Event with the Facts of its Card. No Actor can refuse an Event.

### Core

- **StateKeeper** (Actor): Receives every Fact and every allowed Command in one inbox, records the Facts of each Card, and publishes an Event when a Fact changes.
- **EventBus** (Actor): Sends each Event from the StateKeeper to its listeners ([Modules](architecture/modules.md#6-conductorruntime-libconductorruntime)).
- **Displays** (Actor): Show Events to the Owner, and send the Owner's Commands to the API.
- **CommandPicker** (Actor): Picks the next Commands from each Event ([Modules](architecture/modules.md#5-conductorcore-libconductorcore)).
- **ObanUniqueJob** (Actor): Runs each Command once for each Fingerprint, and drops a repeat ([Signal Loop and State](architecture/loop-and-state.md#5-events-checks-and-commands)).
- **Rules** (Thing): The Stages, Transitions and Checks of a Card's lifecycle ([Modules](architecture/modules.md#4-conductorconfig-libconductorconfig)).
- **Settings** (Thing): The runtime values of the Conductor, such as the values that the Owner saves on the Controls page ([Modules](architecture/modules.md#4-conductorconfig-libconductorconfig)).
- **Fingerprint** (Thing): The value that names the input of one fix Command, so ObanUniqueJob runs the Command once for each input ([Card Lifecycle](architecture/card-lifecycle.md#4-fixes)).
- **Fingerprinter** (Actor): Computes the Fingerprint of the inputs that a Check evaluates ([Modules](architecture/modules.md#5-conductorcore-libconductorcore)).

### Runtime

- **Poller** (Actor): Runs one job again and again at an interval, such as the read of the Board ([Modules](architecture/modules.md#6-conductorruntime-libconductorruntime)). One run is a Poller pass. The old decision records call the Poller pass "the reconcile".
- **Start command** (Thing): `make start`, which starts the Conductor ([ADR 0009](../docs/decisions/0009-start-command.md)).

### Card lifecycle

- **Card** (Thing): One piece of work. The TechLead writes it as a GitHost issue.
- **Card spec** (Thing): The parts of a Card that the Conductor validates before an Engineer builds the Card ([Validation and Review](architecture/validation-and-review.md#2-card-validation)).
- **Stage** (Thing): Where a Card is now: Draft, Build, Review or Done. [Card Lifecycle](architecture/card-lifecycle.md#2-stages) says what each Stage means.
- **Draft**, **Build**, **Review** and **Done** (Thing): The four Stages, in order.
- **Building** (Thing): The label on a Card in Build that has an Engineer. The Conductor sets it and never reads it ([Card Lifecycle](architecture/card-lifecycle.md#drafttobuild)).
- **Irreversible** (Thing): The label `change/irreversible` on a Card whose change cannot be undone. The Owner merges such a Card ([Card Lifecycle](architecture/card-lifecycle.md#the-owners-two-approvals)).
- **Transition** (Thing): One move from a Stage to the next: DraftToBuild, BuildToReview and ReviewToDone, each with a list of Checks, cheapest first ([Card Lifecycle](architecture/card-lifecycle.md#3-transitions-and-checks)).
- **Walk** (Thing): The result of one pass of the StateKeeper through a Card's Transitions, in order: the Stage, the fix Command of the Check that stops the pass, and that fix's Fingerprint. The StateKeeper computes the Walk from the Facts, and never saves it ([Signal Loop and State](architecture/loop-and-state.md)).

### Checks

- **Check** (Thing): One test of one or more Facts, in the list of one Transition. The Conductor runs the test, records Pass or Fail, and posts the result on the Card's pull request as the commit status `conductor/<Check>` ([Card Lifecycle](architecture/card-lifecycle.md#3-transitions-and-checks)).
- **Check template** (Thing): What each Check module gives: its test of Facts, the Facts it reads, its fix Command, and whether it waits on outside work ([Modules](architecture/modules.md#5-conductorcore-libconductorcore)).
- **Pass** (Thing): The result of a Check whose test holds.
- **Fail** (Thing): The result of a Check whose test does not hold.
- **Score** (Thing): A number from 1 to 10 that the Conductor gives a review, always with its reason ([Validation and Review](architecture/validation-and-review.md#5-code-review)).
- **Threshold** (Thing): The lowest Score for which the Conductor records Pass ([Validation and Review](architecture/validation-and-review.md#5-code-review)).
- The built Checks: **MovedIntoBuild**, **PullRequestOpen**, **ReviewNotFailed**, **CIEnded**, **CIGreen**, **CodeReviewPassed**, **Reversible** and **PullRequestMerged**. The tables of [Card Lifecycle](architecture/card-lifecycle.md#3-transitions-and-checks) define each Check.
- **Off the Board** (Thing): A Card that the Owner removed from the Board. Its work ends.
- **FailedCommits** (Thing): The Fact that lists the commits of a Card's pull request on which CI failed.

### Commands

Each Command of the one list `Conductor.Core.CommandNames` is a term here; the term check fails the build on a Command or a Check with no term.

- **StartEngineer** (Thing): The Command that starts the Engineer of a Card in Build, once for each Card ([Card Lifecycle](architecture/card-lifecycle.md#buildtoreview)).
- **TellEngineer** (Thing): The Command that tells an Engineer that CI ended red on a commit of its Card's pull request. It is the fix of `CIGreen` ([Card Lifecycle](architecture/card-lifecycle.md#red-ci)).
- **Fresh Start** or **FreshStart** (Thing): The Command that clears an Engineer's session and gives it its first prompt again, on the same work ([Card Lifecycle](architecture/card-lifecycle.md#the-fresh-start)).
- **Stop Command** or **StopEngineer** (Thing): The Command `stop_engineer` that ends a Card's Engineer when the Card's work ended ([Card Lifecycle](architecture/card-lifecycle.md#the-end-of-an-engineer)).
- **MergePullRequest** (Thing): The Command that merges a Card's pull request at the commit that CI checked. It is the fix of `PullRequestMerged`.
- **ReviewCode** (Thing): The Command that runs the code review of the newest commit of a Card's pull request. It is the fix of `CodeReviewPassed` ([Validation and Review](architecture/validation-and-review.md#5-code-review)).
- **MoveCard** (Thing): The Command that moves a Card into the Board column of its Stage, forward only.
- **PostChecks** (Thing): The Command that posts the result of each Check that a Walk ran, as one commit status `conductor/<Check>` for each Check ([Card Lifecycle](architecture/card-lifecycle.md#3-transitions-and-checks)).
- **ReportChange** (Thing): The Command that writes on a Card that an input the Owner approved changed.
- **ShowState** (Thing): The Command that puts the Now label on a Card.
- **ReportDelay** (Thing): The Command that adds the `Delay` label to a Card and writes its one comment.
- **RedrawRoadmap** (Thing): The Command that writes the newly drawn roadmap graph to its file on its own branch.
- **WriteSettings** (Thing): The Command that writes the settings of the AI Coding Tool of one Engineer or the TechLead, from the tool policy and its live grants.

### Stops

- **Stop** (Thing): One time a Card does not move: its Cause, start, end and who ended it ([decision 0026](../docs/decisions/0026-record-stops-before-checks.md)).
- **Cause** (Thing): Why a Card stops: `owner-decision`, `ci-running`, `ci-failed`, `merge-not-run`, `session-not-ended`, `conductor-error` or `no-reason`.
- **Wait** (Thing): An open Stop under the Time budget of its Cause, such as `ci-running`. The TechLead's To-do list shows it, so the TechLead can end it before it becomes a Delay.
- **Delay** (Thing): A Stop past the Time budget of its Cause. The StateKeeper saves it once, and Conductor alerts the Owner with the `Delay` label and one comment ([the decision](../docs/decisions/20261204204344-a-delay-starts-one-alert.md)).
- **Time budget** (Thing): How long a Stop of one Cause may last before it becomes a Delay.
- **To-do list** (Thing): The open Stops that need the Owner or the TechLead. The Owner's list holds only Delays, at most one for each Card. The TechLead's list holds the Waits, the least time left first.
- **Now label** (Thing): The label `Now: <state>` that shows on a Card what it is doing, such as `Now: waiting on CI`.

### Conductor versions

- **Blue** and **Green** (Thing): The two copies of the Conductor. The Conductor runs on one copy and installs the next version on the other copy ([UI and Operations](architecture/ui-and-operations.md#4-blue-and-green-deploys-and-rollback)).
- **Deploy** (Thing): The step in which the Conductor starts the new version on the other copy, including its smoke test.
- **Standby** (Thing): The copy that a Deploy starts on a new master commit. It does no work until it holds the Lock.
- **Lock** (Thing): The file `~/conductor/lock/conductor.lock`. Only the copy that holds the Lock does the work.
- **RollBack** (Thing): The step in which the Conductor switches back to the old copy when the new version fails.

### Missing terms

A guide uses each word below, but no built part has it yet. The open Card that builds the part adds the term back.

- MISSING: Epic (card 201 builds it).
- MISSING: TokenCounter (card 117 builds the token count).
