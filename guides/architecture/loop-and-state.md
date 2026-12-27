# Signal Loop and State

## 1. Purpose and Goals

> "How could a step that turns a pass into a merge not have an owner? We literally have steps for this that are supposed to be deterministic yes?" (the Owner, 2026-10-31)

This document explains how the Conductor reads the OutsideWorld, calculates the Stage of each Card, and picks Commands.

This design moves three goals forward:

- **Legibility.** Every Actor has one clear job on one path. (checked by review: a second code path for one job)
- **Reliability.** One Actor, the StateKeeper, records all state, so no two parts disagree. (checked by `test/architecture/only_state_keeper_stores_test.exs`)
- **Reproducibility.** The StateKeeper calculates every Stage from recorded Facts, so a restart rebuilds the same state. A restart keeps each Wait that the TechLead read, by its key, from the Action log ([conductor#534](https://git.dendral.net/dendral/conductor/issues/534)) (checked by `test/conductor/core/to_do_reads_test.exs` and `test/laws/stops_laws_test.exs`).

The [decision log](../../docs/decisions/README.md) holds why each rule of this guide is as it is.

(checked by review: a Sensor that calls a Command, or state kept outside the StateKeeper)

---

## 2. The One-Way Signal Loop

The Conductor moves information in one direction. Information enters at the [Boundary](boundary.md#the-rules), through the API or a pull Sensor, and every path joins at the StateKeeper:

**OutsideWorld → Sensor → Fact → StateKeeper → Event → EventBus → CommandPicker → Command → ObanUniqueJob → OutsideWorld**

**Owner, TechLead or Engineer → API → Command → StateKeeper → Event → EventBus → CommandPicker → Command → ObanUniqueJob → OutsideWorld**

**AI Coding Tool → API → webhook → EngineerState → Fact → StateKeeper**

1. **A pull Sensor reads the OutsideWorld.** The Sensor turns raw data into Facts and sends them to the StateKeeper.
2. **The Owner, the TechLead or an Engineer sends a Command or a query, or the AI Coding Tool sends a webhook.** The API receives it, and the Authenticator proves who sent it. The API sends an authenticated Command to the StateKeeper, which records it as a Fact and publishes an Event, so the CommandPicker picks it; hands each authenticated webhook to the EngineerState Sensor, and sends the reply to the caller.
3. **The StateKeeper records the Facts.** The StateKeeper calculates the Stage of each Card, and publishes an Event when a Fact changes.
4. **The EventBus delivers the Event.** The EventBus sends the Event to the Displays and the CommandPicker.
5. **The CommandPicker picks Commands.** The CommandPicker reads the Event and picks the next Commands from the rules. Each Command carries every value that its Command module needs, such as the column of a move. Each Command of an Engineer or a review also carries the Card text and the Epic from the Facts ([conductor#526](https://git.dendral.net/dendral/conductor/issues/526)) (kept by `test/laws/with_card_text_test.exs`).
6. **ObanUniqueJob runs each Command.** ObanUniqueJob runs the Command on the OutsideWorld ([Boundary](boundary.md#the-rules) rule 5). One list contains the name of each Command. Each Command module also declares, in its own file, whether it moves a Card (`moves_card`), and StopTable reads that declaration to find the Command in flight of a Card, so no second list names those Commands ([conductor#525](https://git.dendral.net/dendral/conductor/issues/525)) (kept by `test/conductor/command_files_test.exs`). The CommandPicker picks only the names of that list, and ObanUniqueJob runs the Command module of each name.

ObanUniqueJob reports the result of each run of a Command to the StateKeeper, which writes it into the Action log. A Command that is done is a Fact of its Card at once ([conductor#491](https://git.dendral.net/dendral/conductor/issues/491)), so no Stop and no column waits for the next read of a Sensor. [Section 4](#4-the-statekeeper) gives the rules. A Sensor still reads the OutsideWorld again, and its newer Fact replaces the Fact of the Command.

**A read for one caller sends no Fact.** The DraftCards, EngineerFiles and CapacityHours Sensors have no Poller. Each one reads the OutsideWorld only when the API asks, and the API gives the answer to its caller. No Stage and no Command comes from such an answer ([Modules](modules.md#1-conductorinputs-libconductorinputs)) (checked by review: no check can tell an answer to a caller from a lost Fact).

(checked by review: a Sensor that calls a Command, or a path that skips the StateKeeper)

---

## 3. Sensors

Sensors bring Facts into Conductor, through the pull and push paths of [Boundary](boundary.md#the-rules) rules 3 and 4. [Modules](modules.md#1-conductorinputs-libconductorinputs) lists each Sensor.

```mermaid
flowchart TB
  subgraph PULL[pull Sensors]
    SG[GitHost]
    SB[Board]
    SC[Clock]
    SN[Engineers]
    SM[Measures]
    SCP[Capacity]
    SCI[CI]
  end
  subgraph PUSH[push Sensors]
    SE[EngineerState]
    SS[SessionEnd]
  end

  subgraph API[API]
    AUTH{Authenticator}
  end
  AI[AI Coding Tool]-->|webhooks|API
  API-->|webhooks|SE
  API-->|session ends|SS

  SK[(StateKeeper)]
  PULL-->|Facts|SK
  PUSH-->|Facts|SK
```

- **Sensors map data; they never decide.** A Sensor turns raw outside data into Facts. A Sensor never calculates a Stage and never picks a Command.
- **Sensors report moments, not durations.** A Sensor records each time as exact Unix seconds. The CommandPicker and the Displays calculate elapsed minutes from the Clock time in the Event. Each green and merge time of the merge budget is the time that Gitea stamped, never the time of the Clock Fact that read it ([conductor#537](https://git.dendral.net/dendral/conductor/issues/537)) (kept by `test/conductor/core/stops_test.exs`).
- **Sensors run independently.** Each Sensor runs in its own process. The Clock Sensor never stops another Sensor's read. When a read runs past its time limit, the Conductor stops it and records a timeout Fact. When a Sensor fails two reads in a row, the Conductor records that Sensor as unreachable. "Each pull Sensor but the Clock reports the end of each read" ([conductor#722](https://git.dendral.net/dendral/conductor/issues/722)) (kept by `test/conductor/inputs/poller_pass_test.exs`).
- **The Measures Sensor reads again soon after a failed read.** The Measures Sensor reads at the start and then every 10 minutes. After a failed read, it reads again within 30 seconds, until one read succeeds. It reads at most 8 merges at the same time. So the first read after a Deploy ends within 30 seconds, also with 150 merges in 7 days ([conductor#722](https://git.dendral.net/dendral/conductor/issues/722)) (kept by `test/features/conductor_722_test.exs`).
- **The Capacity Sensor reads the store of the machine metrics.** It reads every 10 minutes, one range query for each kind of capacity signal, and sends one `CapacityRead` Fact. It compares nothing with a budget ([UI and Operations](ui-and-operations.md#6-capacity-budgets)) (kept by `test/conductor/inputs/poller_pass_test.exs`).
- **The MasterCI Sensor reads the CI result of the newest commits of master.** It reads every 30 seconds, and sends one `MasterCI` Fact for each repo of `MERGE_WITHOUT_SECOND_CI` and for the repo of Conductor. A Fact holds at most 20 commits, back to the newest green one. The StateKeeper keeps the newest Fact of each repo in memory only. The TechLead's to-do list and Deploy read it ([conductor#777](https://git.dendral.net/dendral/conductor/issues/777)) (kept by `test/conductor/inputs/sensors/master_ci_test.exs`).
- **The CI Sensor reads the CI jobs of every repo.** It reads every 10 minutes, and sends one `CiJobs` Fact. One read takes at most 40 runs and 200 jobs, and stops after 5 seconds. The StateKeeper keeps the runs of 7 days in memory only. So after a restart, each read also goes on with older runs until the 7 days are there ([conductor#670](https://git.dendral.net/dendral/conductor/issues/670)) (kept by `test/conductor/inputs/sensors/ci_test.exs` and `test/features/conductor_670_test.exs`).
- **The GitHost Sensor reads cheap lists first.** On each read, the GitHost Sensor gets one short list of Cards for each repository, and one list of each of the Board's Draft, Build and Review columns, in any repo. It gets detail data (`timeline` and `comments`) only for active or changed Cards, up to a fixed number each read. The GitHost Sensor holds no Stage or label rules of its own.
- **Each Sensor read is bounded.** For the roadmap graph and the dependency tray, the GitHost Sensor reads one dependency list for each open Card of the Board's Draft, Build and Review columns and for each open Card of the roadmap milestone, a Card in both once: for N open Cards on the Board and M more open Cards of the roadmap milestone off the Board, N + M dependency lists. It reads one milestone for each milestone that holds one of these Cards ([conductor#465](https://git.dendral.net/dendral/conductor/issues/465)) (kept by `test/conductor/inputs/sensors/git_host_dependencies_test.exs`). For the graphs of the Milestones panel, it reads one list of the repos of the organization, one list of the open milestones of each of those repos, one list of Cards of each open milestone title and of each milestone title that holds an open Card of the Board, over every repo of the organization, and one dependency list of each Card of those milestones, each Card once ([conductor#476](https://git.dendral.net/dendral/conductor/issues/476), [conductor#483](https://git.dendral.net/dendral/conductor/issues/483), [conductor#485](https://git.dendral.net/dendral/conductor/issues/485)) (kept by `test/conductor/inputs/sensors/git_host_milestone_graph_test.exs`).
- **The GitHost Sensor reads marker comments.** The GitHost Sensor reads the append-only HTML marker comments on Cards and pull requests ([Card Lifecycle](card-lifecycle.md#5-append-only-marker-comments-and-board-sync)), and turns them into Facts.
- **The Board Sensor reads column positions.** The Board Sensor reads the `Build` and `Review` columns of the Board, and reports the column and `Build` rank of each Card to the StateKeeper. It also reads the column of each Card that the StateKeeper last saw in `Build` or `Review` and that left them, so the StateKeeper sees a Card that the Owner moves back to `Draft`. It also reads the Card of each open Stop that the StateKeeper does not hold, in any column ([conductor#542](https://git.dendral.net/dendral/conductor/issues/542)). It reads no other Card in `Draft` or `Done`: the DraftCards Sensor lists the Cards in `Draft` when the Owner's grant line names a bare number ([Tool Policy](tool-policy.md#4-the-owners-override)).
- **The Clock Sensor gives the time.** The Clock Sensor sends one `Clock` Fact to the StateKeeper each second, on its own Poller, with the time to the second. It never waits for the read of another Sensor. The API reads the time from the Clock Sensor when a request needs it, such as the time limit of a grant. No other Actor reads the system clock.
- **The StateKeeper timestamps every Event.** The StateKeeper timestamps each Event and saves it in its database. When a Command reports a result, the StateKeeper timestamps the result Event and saves it. The Command posts its result on the Card.
- **The EngineerState Sensor reads AI sessions.** The hooks of each AI session, an Engineer's or the TechLead's, send each hook input to the API with the session's token. The API hands each one to the EngineerState Sensor, which sends one `EngineerHook` Fact to the StateKeeper. No hook writes a state file. The StateKeeper gives each hook the next sequence number of its session, and keeps one state of each running session: working after a prompt, idle after the end of a turn, or asking while a dialog is open. The StateKeeper saves the state, so a restart keeps it, and the `SessionEnd` Fact removes it. The StateKeeper records each Wait and each Delay of the Engineer from that state: an idle or asking Engineer is Waiting while its Card has a Wait, and Delayed while its Card has a Delay. It never trusts a status that the Engineer reports about itself ([conductor#121](https://git.dendral.net/dendral/conductor/issues/121)).
  - "The EngineerState Sensor takes the time from the Clock, never from the Engineer": the time of the last `Clock` Fact (kept by `credo/checks/only_clock_reads_time.ex`).
  - A dialog opens at a permission notice or at a question of the main agent, and closes only at the next prompt or at the main agent's next tool end. "A subagent's tool that ends never ends the asking state of its Engineer". (kept by `test/features/conductor_121_test.exs`)
  - "A tool call proves that a session with no state works": a Deploy can lose the first hook of a session, its prompt. So the end of a tool call sets a session with no known state to working. The call can be of the main agent or of a subagent. The state names no sender ([conductor#764](https://git.dendral.net/dendral/conductor/issues/764)). (kept by `test/conductor/core/engineer_state_test.exs`)
  - "A late hook of an older session changes no state": the StateKeeper drops each hook of a session that ended less than 10 seconds ago, by the session id of Claude Code ([conductor#764](https://git.dendral.net/dendral/conductor/issues/764)). (kept by `test/conductor/runtime/session_ids_test.exs`)
  - "A later notice of an open dialog keeps the dialog's start": Claude Code sends a permission notice about 6 seconds after a question, for the same dialog. So Conductor keeps one `owner-decision` Stop for the Card, from the question. `Conductor.Core.EngineerState` is the one home of the state, working, asking or idle, that the Stops read ([conductor#536](https://git.dendral.net/dendral/conductor/issues/536)) (kept by `test/conductor/core/engineer_state_test.exs`).
  - The StateKeeper is one process, so "Two hooks of one session at the same time are both recorded, in order". (kept by `test/features/conductor_121_test.exs`)
  - "An Engineer that waits for a person is asking, whatever its words": an idle Engineer of a Card in Build with no pull request and no CI gets a Stop of the Cause `tech-lead-decision` ([conductor#650](https://git.dendral.net/dendral/conductor/issues/650)). (kept by `test/features/conductor_121_test.exs`)
  - "A StopFailure of any error ends the turn": Claude Code sends the hook `StopFailure` in place of `Stop` when its API fails. The Engineer is then idle, and Conductor may type into its session. Only a `Stop` answers a Comment, so no merge goes ahead of one ([conductor#746](https://git.dendral.net/dendral/conductor/issues/746)). (kept by `test/conductor/core/engineer_state_test.exs`)
  - "A background job of the main agent keeps the Engineer waiting on it": the end of a Bash call with `run_in_background: true` opens a job, and the `Stop` of each turn gives the background tasks that still run (`background_tasks` of Claude Code's `Stop` hook input). An idle Engineer with a job gets no `owner-decision` and no `no-reason` Stop ([conductor#492](https://git.dendral.net/dendral/conductor/issues/492)). (kept by `test/conductor/core/engineer_state_test.exs`)
  - "A refusal of the guard holds only while the Engineer is stuck on it": a refusal of the AI Coding Tool's guard is one of the hooks of the session, and the state keeps the refused call while the refusal is the newest hook, or after the end of the turn right after it. Each other later hook drops it ([conductor#512](https://git.dendral.net/dendral/conductor/issues/512)). (kept by `test/conductor/core/engineer_state_test.exs`)
- **One rule names the sender of a prompt.** `Conductor.Core.EngineerState.from/2` names who sent each prompt: the TechLead or Conductor by their marker, the Engineer for a prompt that its AI Coding Tool typed, such as the wake-up at the end of a background job, and else the Owner. The EngineerState Sensor, the hook route of the TechLead's chat and the Measures Sensor each call it, and no Adapter decides a sender ([conductor#524](https://git.dendral.net/dendral/conductor/issues/524)). (kept by `test/conductor/core/engineer_state_test.exs`)

---

## 4. The StateKeeper

The StateKeeper is the one central process that records the Facts of each Card and calculates state.

```mermaid
flowchart TD
  SEN[Sensors]
  UD{Fact}

  subgraph ST[ ]
    SK[(StateKeeper)]
    FP[Fingerprints]
    EV[Events]
  end

SEN-->UD
UD-->SK
SK-->FP
FP-->EV

```

- **One StateKeeper records all Cards.** Only the Conductor copy that holds the lock runs the StateKeeper ([Security and Policy](security-and-policy.md#4-the-lock)).
- **The StateKeeper calculates state from Facts.** The StateKeeper records only Facts from Sensors and authenticated Commands from the API. It never stores a separate copy of a Card's Stage ([Card Lifecycle](card-lifecycle.md#2-stages)). The module of each table states the home of its data beside its bound: Gitea, the job queue, memory rebuilt at start, or Conductor's own record (checked by `test/architecture/stores_declare_bounds_test.exs`). The offer that the Owner's "yes" grants derives from the `EngineerHook` Fact of the TechLead's `Stop`, not from a copy in memory. (checked by `test/features/conductor_461_test.exs`, scenario "The offer outlives a restart")
- **The Clock is a Sensor like the others.** Each second, the Clock Sensor sends one `Clock` Fact. When the time passes a Card's due time, the StateKeeper publishes an Event. The CommandPicker decides from that Event, as from any other Event. The StateKeeper never picks Commands.
- **A Command result is a Fact.** In the call that writes the Action log, the StateKeeper turns each run that is done into the Facts of its Card ([conductor#491](https://git.dendral.net/dendral/conductor/issues/491)). A move, a move into Build and a put in Draft give the Card's `Column` Fact, as the Board Sensor would, so the `card` query gives the new column at once. "A Command result changes the Facts of its Card, and the `card` query gives the new column" (kept by `test/conductor/runtime/stop_recorder_test.exs` and `test/conductor/runtime/state_keeper_test.exs`). A merge gives the merged head, and a `stop_engineer` gives the ask to end the Card's session. The Stops read these two from the job queue at each Clock Fact, so a restart keeps them. ObanUniqueJob keeps the result text and the Clock time of each run in its job. `CommandResults.done?/1` is the one reader of a done result ([conductor#545](https://git.dendral.net/dendral/conductor/issues/545)) (kept by `test/conductor/runtime/oban_unique_job_test.exs` and `test/conductor/core/command_results_test.exs`). "A restart gives the same Stops": a warm start and an empty start give each Card the same Stops. Both read the same Facts and done jobs (kept by `test/laws/stops_laws_test.exs`).
- **A Fact can be unknown.** A Fact that the StateKeeper did not read yet is unknown, not empty: the Build queue before the first one after a start, and the required checks of an older commit than the head of the pull request. "The Rules of the Stops read an unknown Fact as unknown": a Card with an unknown Fact keeps its open Stop and starts no `no-reason` Stop (kept by `test/conductor/core/stops_test.exs`). "No Stop contradicts a finished Command, and an unread Fact never gives a Stop that says nothing to wait on", for every generated Card state (kept by `test/laws/stops_laws_test.exs` and `test/laws/support/stops_laws.ex`), and Lean proves both laws for the last step of the Rules, `Conductor.Core.Stops.Known` (kept by `test/laws/support/lean/StopsLemmas.lean`). A Card that the StateKeeper holds no Facts of is unknown as a whole, for example after a start ([conductor#542](https://git.dendral.net/dendral/conductor/issues/542)). "A Fact that the StateKeeper did not read since the Card's newest write is unknown": the newest write is the Engineer's newest hook or the Card's newest done Command, such as a push, the end of a code review or a merge. Until the next read, the Rules start no Stop from the Facts of the Card and keep its open Stop. An Engineer on a dialog still waits on the Owner ([conductor#600](https://git.dendral.net/dendral/conductor/issues/600)) (kept by `test/laws/stops_laws_test.exs`). A green Card behind master has an unknown place until a Build queue holds it in the merge queue. The Board Sensor reads the Card of each open Stop that the StateKeeper does not hold. "An unread Card keeps its open Stop": the Stop keeps its id until that read. So a restart sends no Delay again (kept by `test/laws/stops_laws_test.exs` and `test/laws/support/stops_laws.ex`).
- **The StateKeeper keeps each fact in one source, in the Owner's order.** The Owner decided the order of the sources of state. First comes the Card on Gitea, then the job queue in SQLite. Memory holds only what neither can hold ([conductor#545](https://git.dendral.net/dendral/conductor/issues/545)). A second copy of a fact can disagree with its source, so the StateKeeper keeps none. "The StateKeeper starts empty": it saves no copy of a Card's Facts. "Conductor's database holds no saved copy of the Card Facts": a migration dropped the table of the saved Facts ([conductor#546](https://git.dendral.net/dendral/conductor/issues/546)) (kept by `test/conductor/runtime/state_keeper_restart_test.exs`). After a start, the Sensors read each Card from Gitea. So the first walk of each Card publishes its `CardChanged`. "A restart changes no stopped state and sends no alert again": until the Board Sensor sends a Card's column, no Sensor read the whole Card since the start, as the column comes last. Each decision maker then reads the Card as unknown ([conductor#649](https://git.dendral.net/dendral/conductor/issues/649)). The Stops keep the open Stop and start none, the Authenticator answers "retry" to the Card's Engineer, and `Work.over/2` ends no work. A wait on Conductor starts at the Clock Fact that first shows it, the start budget of the Engineer moves later by the time that the API refused its hooks, and a new start of the Engineer or a newer push supersedes a failed Command (kept by `test/laws/stops_laws_test.exs`). The Engineers Sensor sends no `Engineers` Fact before the first Board read since the start. Until that read, the StateKeeper holds no Card that gives an Engineer's Card the capitals of its repo ([conductor#689](https://git.dendral.net/dendral/conductor/issues/689)) (kept by `test/conductor/inputs/sensors/engineers_test.exs`). ObanUniqueJob drops each Command that ran already, so a restart repeats no Command (kept by `test/conductor/runtime/state_keeper_restart_test.exs`). The fix job of a request to run a Check again names the Check and the time of the request. "A restart holds each request to run a Check again": the StateKeeper rebuilds each request from the Card's stored jobs. It does this at the first Fact of the Card (kept by `test/conductor/runtime/state_keeper_restart_test.exs`). A Card whose Stage is later than its column gets its `CardChanged` at its first walk. The CommandPicker then moves it by its column order, `CommandPicker.later?/2` (kept by `test/conductor/core/command_picker_test.exs` and `test/laws/command_picker_laws_test.exs`). "Each module reads the Board columns from the CommandPicker": the Board Sensor, the API, the StateKeeper and the Core call `CommandPicker.columns/2` for the columns from one Stage to another. No module writes a list of its own ([conductor#587](https://git.dendral.net/dendral/conductor/issues/587)) (checked by review: a search cannot tell a list of columns from other text that names them).

---

## 5. Events, Checks and Commands

```mermaid
flowchart TD
  SK[(StateKeeper)]
  subgraph EB[EventBus]
    EV[Event]
  end

  DS[Displays]

  PICK[CommandPicker]
  OJ{ObanUniqueJob}
  CMD[Commands]
  DROP((dropped))
  
  SK-->EV
  EV-->DS
  EV-->PICK
  PICK-->OJ
  OJ-->|new|CMD
  OJ-->|repeat|DROP
  CMD-->OW([OutsideWorld])
```

- **Only the StateKeeper publishes Card Events.** When a Fact of a Card changes, the StateKeeper calculates its Stage again and publishes one past-tense Event (for example `CardChanged`, `CiPassed` or `PrMerged`) on the EventBus.
- **Displays subscribe before they load state.** [UI and Operations](ui-and-operations.md#2-displays-and-the-progress-page) gives the order.
- **The CommandPicker is a pure function.** It picks Commands from Events only ([Modules](modules.md#5-conductorcore-libconductorcore)).
- **Fingerprints stop duplicate Commands.** The Fingerprinter creates a fingerprint by hashing a Check input. The Check only recomputes the input if the fingerprint changes. ObanUniqueJob saves each Command in SQLite, keyed by Card, Command and fingerprint. When the CommandPicker picks the same Command for the same fingerprint again, ObanUniqueJob drops the repeat.
- **Commands are safe to run twice.** When the Conductor restarts while ObanUniqueJob runs a Command, the next active copy runs the Command again. Each Command first checks the target state, or writes a marker that is the same on a second run, so a second run does no harm.

(checked by review: a Command that does harm when it runs twice)

---

## 6. Timers

A timer is a call such as `Process.send_after`, `:timer.send_interval`, `Process.sleep` or `receive ... after`. Every timer outside the Clock has one kind, and each kind has one place in the design. The owner decided the kinds and their places on Wed 2026-11-25 and Fri 2026-11-27.

| Kind | What the timer is for | Its place in the design |
|---|---|---|
| Due time | It waits for a time that decides a Card's state, such as the end of a block. | The StateKeeper's pass on each `Clock` Fact handles it and publishes an Event. |
| Poll loop | It reads something outside the StateKeeper, or does other outside work, again and again at an interval. | The Poller (`Conductor.Runtime.Poller`) runs it: the one shared loop, which runs a job at an interval and skips a tick while the last run still goes. Each pull Sensor runs on its own Poller, with a time limit for each read, and its Facts reach the StateKeeper. Every poll loop of Deploy, which runs without the runtime, runs on the Poller too (below). |
| Display refresh | It redraws a Display for stored or outside data. | The Display's EventBus subscription to the Event of the data it shows (`modules.md`: a Display updates when the Facts it shows change). |
| Wait in an action | It waits inside one action for something outside the Card, with a time limit, such as the new copy of Conductor that starts during a Deploy. | One shared wait function, `Conductor.Runtime.Poller.wait_until/2`, which runs without the Clock and without the runtime. |
| Kept | It is none of the four: `Task.yield` that waits for one task, a read of the mailbox with a limit of 0 ms, or a Display that only redraws the time. | It stays, as a named exception with its reason. It is no gap, and the check gives no warning for it. |

- **Only a wait for a Card's due time is the StateKeeper's concern.** A poll loop and a wait inside one action are other concerns, and the owner fixes only the timers that the owner wants fixed.
- **A minute that passes changes no Card's state.** So no Event for the minute exists, and a Display that only redraws the time (`ProgressLive` `:minute`) is kept: it decides no state and takes the time from the StateKeeper.
- **Every timer of Deploy is a poll loop, a wait in an action or kept, never a due time or a Display refresh.** Deploy (`Conductor.Runtime.Deploy` and its parts) runs without the Clock and the runtime, so no StateKeeper pass and no Display runs in it.
- **Each timer has one entry.** The scan file `test/support/gap_scan/timers.ex` holds the kind of each timer by its timer key: the module, the function that holds it, the call and the message. A timer with no entry, and an entry with no timer, fail `test/architecture/timers_scan_test.exs`; the card that moves a timer deletes its entry. A kept timer's entry gives its reason. (kept by `test/architecture/timers_scan_test.exs`)
- **Every loop calls one shared function, from a library that we do not maintain.** The Poller runs on `Periodic` of the package `parent`.
