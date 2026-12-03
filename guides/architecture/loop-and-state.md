# Signal Loop and State

## 1. Purpose and Goals

This document explains how the Conductor reads the OutsideWorld, calculates the Stage of each Card, and picks Commands.

This design moves three goals forward:

- **Legibility.** Every Actor has one clear job on one path.
- **Reliability.** One Actor, the StateKeeper, records all state, so no two parts disagree.
- **Reproducibility.** The StateKeeper calculates every Stage from recorded Facts, so a restart rebuilds the same state.

---

## 2. The One-Way Signal Loop

The Conductor moves information in one direction. Information enters at the [Boundary](boundary.md#the-rules), through the API or a pull Sensor, and every path joins at the StateKeeper:

**OutsideWorld → Sensor → Fact → StateKeeper → Event → EventBus → CommandPicker → Command → ObanUniqueJob → OutsideWorld**

**Role → API → Command → StateKeeper → Event → EventBus → CommandPicker → Command → ObanUniqueJob → OutsideWorld**

**AI Coding Tool → API → webhook → EngineerState → Fact → StateKeeper**

1. **A pull Sensor reads the OutsideWorld.** The Sensor turns raw data into Facts and sends an Update to the StateKeeper.
2. **A Role sends a Command or a Query, or the AI Coding Tool sends a webhook.** The API receives it, and the Authenticator proves who sent it. The API sends an authenticated Command to the StateKeeper, which records it as a Fact and publishes an Event, so the CommandPicker picks it; hands each authenticated webhook to the EngineerState Sensor, and sends the reply to the caller.
3. **The StateKeeper records the Facts.** The StateKeeper calculates the Stage of each Card, and publishes an Event when a Fact changes.
4. **The EventBus delivers the Event.** The EventBus sends the Event to the Displays and the CommandPicker.
5. **The CommandPicker picks Commands.** The CommandPicker reads the Event and picks the next Commands from the rules. Each Command carries every value that its Command module needs, such as the column of a move.
6. **ObanUniqueJob runs each Command.** ObanUniqueJob runs the Command on the OutsideWorld ([Boundary](boundary.md#the-rules) rule 5). One list holds the name of each Command. The CommandPicker picks only the names of that list, and ObanUniqueJob runs the Command module of each name.

ObanUniqueJob does not report the result of a Command to the StateKeeper. A Sensor sees the change when it reads the OutsideWorld again.

---

## 3. Sensors

Sensors bring Facts into Conductor, through the pull and push paths of [Boundary](boundary.md#the-rules) rules 3 and 4. [Modules](modules.md#1-conductorinputs-libconductorinputs) lists each Sensor.

```mermaid
flowchart TB
  subgraph PULL[Pull Sensors]
    SG[GitHost]
    SB[Board]
    SC[Clock]
    ST[TokenCounter]
    SO[Goals]
  end
  subgraph PUSH[Push Sensors]
    SE[EngineerState]
  end

  subgraph API[API]
    AUTH{Authenticator}
  end
  AI[AI Coding Tool]-->|webhooks|API
  API-->|webhooks|SE

  SK[(StateKeeper)]
  PULL-->|Facts|SK
  PUSH-->|Facts|SK
```

- **Sensors map data; they never decide.** A Sensor turns raw outside data into Facts. A Sensor never calculates a Stage and never picks a Command.
- **Sensors report moments, not durations.** A Sensor records each time as exact Unix seconds. The CommandPicker and the Displays calculate elapsed minutes from the Clock time in the Event.
- **Sensors run independently.** Each Sensor runs in its own process. The Clock Sensor never stops another Sensor's read. When a read runs past its time limit, the Conductor stops it and records a timeout Fact. When a Sensor fails two reads in a row, the Conductor records that Sensor as unreachable.
- **The GitHost Sensor reads cheap lists first.** On each read, the GitHost Sensor gets one short list of Cards for each repository. It gets detail data (`timeline`, `comments` and `dependencies`) only for active or changed Cards, up to a fixed number each read. The GitHost Sensor holds no Stage or label rules of its own.
- **The GitHost Sensor reads marker comments.** The GitHost Sensor reads the append-only HTML marker comments on Cards and pull requests ([Card Lifecycle](card-lifecycle.md#5-append-only-marker-comments-and-board-sync)), and turns them into Facts.
- **The Board Sensor reads column positions.** The Board Sensor reads the `Build` and `Review` columns of the Board, and reports the column and `Build` rank of each Card to the StateKeeper. It also reads the column of each Card that the StateKeeper last saw in `Build` or `Review` and that left them, so the StateKeeper sees a Card that the Owner moves back to `Draft`. It reads no other Card in `Draft` or `Done` ([0031](../../docs/decisions/0031-board-sensor-reads-cards-that-left.md)).
- **The Clock Sensor gives the time.** The Clock Sensor reads the system time once each second and sends an Update to the StateKeeper. No other Actor reads the system clock.
- **The StateKeeper timestamps every Event.** The StateKeeper timestamps each Event and saves it in its database. When a Command reports a result, the StateKeeper timestamps the result Event and saves it. The Command posts its result on the Card.
- **The EngineerState Sensor reads AI sessions.** The EngineerState Sensor receives the webhooks that the AI Coding Tool sends, only through the API. It keeps the Update with the newest time and drops older Updates. The StateKeeper calculates the Engineer's status (`working`, `waiting`, `delayed` or `stopped`) from Facts, keeps it as one Fact, and records each Wait and each Delay. It never trusts a status that the Engineer reports about itself.

---

## 4. The StateKeeper

The StateKeeper is the one central process that records the Facts of each Card and calculates state.

```mermaid
flowchart TD
  SEN[Sensors]
  UD{Update}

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
- **The StateKeeper calculates state from Facts.** The StateKeeper records only Facts from Sensors and authenticated Commands from the API. It never stores a separate copy of a Card's Stage ([Card Lifecycle](card-lifecycle.md#2-stages)).
- **The Clock is a Sensor like the others.** Each second, the Clock Sensor sends a time Update. When the time passes a Card's due time, the StateKeeper publishes an Event. The CommandPicker decides from that Event, as from any other Event. The StateKeeper never picks Commands.
- **The StateKeeper saves open Facts for fast restarts.** The StateKeeper saves the Facts of each open Card in the `card_states` table of the Repo, each time they change, and deletes the row when the Card reaches Done. At start, the StateKeeper reads every row and computes each walk again, so a restart publishes no Event for a Card that did not change. The reconcile gives a Card with no row its Facts again ([0011](../../docs/decisions/0011-facts-in-sqlite.md)).

---

## 5. Events, Decisions and Commands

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
  DROP((Dropped))
  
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
- **Fingerprints stop duplicate Commands.** The Fingerprinter creates a fingerprint by hashing a CheckStep input. The CheckStep only recomputes the input if the fingerprint changes. ObanUniqueJob saves each Command in SQLite, keyed by Card, Command and fingerprint. When the CommandPicker picks the same Command for the same fingerprint again, ObanUniqueJob drops the repeat.
- **Commands are safe to run twice.** When the Conductor restarts while ObanUniqueJob runs a Command, the next active copy runs the Command again. Each Command first checks the target state, or writes a marker that is the same on a second run, so a second run does no harm.

---

## 6. Timers

A timer is a call of the list of `Harness.Check.TimerWarner` (`Process.send_after`, `:timer.send_interval`, `Process.sleep`, `receive ... after` and the others). Every timer outside the Clock has one kind, and each kind has one place in the design. The owner decided the kinds and their places on Wed 2026-11-25 and Fri 2026-11-27. `mix harness.gap_report` prints one gap test for each timer that the design moves, with its module, its function, its line, its kind and its place.

| Kind | What the timer is for | Its place in the design |
|---|---|---|
| Due time | It waits for a time that decides a Card's state, such as the end of a block. | The StateKeeper's pass on each time Update of the Clock handles it and publishes an Event. |
| Poll loop | It reads something outside the StateKeeper, or does other outside work, again and again at an interval. | The Poller (`Conductor.Runtime.Poller`) runs it: the one shared loop, which runs a job at an interval and skips a tick while the last run still goes. A Sensor runs on the Poller, and its Facts reach the StateKeeper. Every poll loop of Deploy, which runs without the runtime, runs on the Poller too (below). |
| Display refresh | It redraws a Display for stored or outside data. | The Display's EventBus subscription to the Event of the data it shows (`modules.md`: a Display updates when the Facts it shows change). |
| Wait in an action | It waits inside one action for something outside the Card, with a time limit, such as the new copy of Conductor that starts during a Deploy. | One shared wait function, which runs without the Clock and without the runtime. |
| Kept | It is none of the four: `Task.yield` that waits for one task, a read of the mailbox with a limit of 0 ms, or a Display that only redraws the time. | It stays, as a named exception with its reason (`Harness.Check.TimerWarner.kept/0`). It is no gap, and the check gives no warning for it. |

- **Only a wait for a Card's due time is the StateKeeper's concern.** A poll loop and a wait inside one action are other concerns, and the owner fixes only the timers that the owner wants fixed.
- **A minute that passes changes no Card's state.** So no Event for the minute exists, and a Display that only redraws the time (`ProgressLive` `:minute`) is kept: it decides no state and takes the time from the StateKeeper.
- **Every timer of Deploy is a poll loop, a wait in an action or kept, never a due time or a Display refresh.** Deploy (`Conductor.Runtime.Deploy` and its parts) runs without the Clock and the runtime, so no StateKeeper pass and no Display runs in it.
- **Each timer has one entry.** The scan file `test/support/gap_scan/timers.ex` holds the kind of each timer by its timer key: the module, the function that holds it, the call and the message. A timer with no entry and no kept item fails `timers_scan_test.exs`; an entry that matches no timer is a gap test that passes, which the card that moved the timer deletes.
- **Every loop calls one shared function, from a library that we do not maintain.** The choice is below. The expand card of the timer triplet adds it to `mix.exs`; this section adds no library.

### The library of the Poller and the shared wait

An Engineer compared what the Runner's timer and the Deploy loops can run on: `Periodic` of the Hex package `parent`, the Cron plugin of Oban, `Quantum` and `:timer.send_interval/2` of Erlang. `Periodic` is the choice. The Cron plugin of Oban is a dependency already, but its plugins are off (`config/runtime.exs`), it runs at set times of day only, and it needs the database, which Deploy has not. `Quantum` (Apache-2.0, 3.4.0, 2021-08-10) is a cron scheduler for jobs at set times of day, and its last release is old. `:timer.send_interval/2` has no option for overlap, so each caller would write its own.

- **Library:** `Periodic` of the Hex package `parent` (https://hex.pm/packages/parent), by Saša Jurić.
- **Version:** 0.13.0.
- **Licence:** MIT.
- **Last release:** 0.13.0 on 2026-06-02 (the release before it is 0.12.1 of 2021-10-10).
- **Option for overlap:** `:on_overlap`, one of `:run` (the default: a new job starts while the previous job runs), `:ignore` (the new tick is dropped, as the Runner does today) or `:stop_previous` (the running job stops and the new one starts). `:delay_mode` is `:regular` (the interval counts from the start of a job) or `:shifted` (it counts from the end).
- **How a test runs a tick without real time:** start the loop with `mode: :manual`, which sets no timer, and call `Periodic.Test.sync_tick(pid_or_name)`. It runs one job, waits for it and returns `{:ok, reason}`, so the test sleeps for nothing.
- **Runs without the Clock and the runtime:** yes. `Periodic.start_link/1` is one process of the `:parent` application, which starts on its own, and it needs no Clock, no StateKeeper and no part of the supervision tree of Conductor, so Deploy may use the Poller.
- **The shared wait function:** `Periodic` has no function that waits until a condition holds or a time limit passes, so the library has none to call. The shared wait function is one small function of ours that starts a `Periodic` loop whose job checks the condition (`on_overlap: :ignore`), and returns when the job says it holds or the caller's time limit ends; that limit is the one timer the function keeps, and it is named in `kept/0`. Its tests use the same version, licence and last release as above, and run a tick with `mode: :manual` and `Periodic.Test.sync_tick/1`, so they use no real time. The expand card builds it.
- **A job at a time of day** (the Goals Sensor `Conductor.Inputs.Sensors.Goals`, one pass after 6 AM Eastern): a Sensor on the Poller. Its read takes the time from the Clock's time Fact and runs the pass once after 6 AM Eastern, so it needs no second scheduler and no Oban Cron plugin, whose plugins are off and which would add a third loop.
