# Conductor Design Review, Pass 1

Fable wrote this file for [card 145: The Owner sees where Conductor's design can be simpler or better for its four goals, so agents follow it more easily](http://127.0.0.1:3000/dendral/conductor/issues/145), on Fri 2026-12-04, at `origin/master` a7171c6. Each change below is a proposal for the Owner, not a decision. A proposal that removes text is listed before one that adds text.

**What Fable read.** The guides in `guides/`, every record in `docs/decisions/`, `ROADMAP.md`, `ROADMAP-GRAPH.md`, `goals.md` of dendral/guides, the shared guides on the ubiquitous language, the decision log, changing code and how we work, the "Stop:" comments of cards 103, 108, 110, 171 and 188, the read-only database copy, and the lines of the corrections index `feedback/index.md` (dendral/memory) that name Conductor, a guide, a design or a rule. Fable read `lib/` only to check a claim of a guide.

**What Fable could not read.** The full corrections index: the Gitea API gave it as one JSON line of 91,881 characters, and the session's shell rules refused the decode into a file. Fable read the lines that matched the search above (about 60 of them). Fable did not run `mix test` or `mix precommit`.

**How to read a part.** Each part has the five points of the card: (1) the goals the design serves, (2) where a simpler design exists and what it removes, (3) where an agent can misread the design and the change that helps, (4) what each change costs and which goal it can hurt, (5) where the design departs from the platform standard and whether the reason holds. Each claim names its evidence: a `file:line`, a query and its result, a Stop comment, a correction line or a doc link.

---

## Summary: the biggest simplifications, in order of value

1. **The guides describe a target that does not exist, as if it did.** Card Lifecycle lists 17 CheckSteps; `lib/` holds 8 (`ls lib/conductor/core/lifecycle/check_steps`). `DraftToBuild` lists 3 CheckSteps; the code runs 1 (`draft_to_build.ex:13`). Five guides name `Harness.*` modules that do not exist in Conductor (`grep -r "Harness\." guides/` gives 10 lines; `grep -r "defmodule Harness" lib/` gives none). An agent cannot tell the built rule from the planned one, so it writes code and Cards against a rule that is not there ([Part 1](#part-1-card-lifecycle), [Part 3](#part-3-modules)). **Proposal:** one marker for every unbuilt paragraph, or move the unbuilt text to its Card. Mark in one pass; it removes the ambiguity from about 40 paragraphs.
2. **`ReviewToDone` repeats five CheckSteps of `BuildToReview`.** The walk runs the Transitions in order and stops at the first Fail (`card-lifecycle.md:24`). So a Card in Review has passed `NoBlockers`, `PullRequestOpen`, `CommitMatches`, `RequiredChecksReported` and `CIGreen` already. The five rows of `card-lifecycle.md:199-206` that repeat them can go. `ReviewToDone` then holds `NotHeld`, `MasterCurrent`, `NoShortcuts`, `CodeReviewPassed`, `Reversible` and the merge.
3. **Two fix mechanisms where one does the job.** Section 4 of Card Lifecycle designs "fix tried" markers, a MarkerWriter, an Iteration budget and an Escalate Command (`card-lifecycle.md:229-266`). None is built (ADR 0015: "the MarkerWriter does not exist"; `CommandNames` has no `escalate`, `command_names.ex:10-23`). What the code does instead works: the Fresh Start counts failed commits (ADR 0015), the code review counts its own reviews (the decision [code review never loops](docs/decisions/20261204205500-code-review-never-loops.md)), and a Stop past its Time budget becomes a Delay that alerts the Owner (the decision [a Delay starts one alert](docs/decisions/20261204204344-a-delay-starts-one-alert.md)). **Proposal:** delete section 4's marker and Escalate design, and write one rule: a CheckStep's fix runs once for each new input; a Card that does not move becomes a Delay. It removes 6 terms from the ubiquitous language.
4. **The "Under the Hood" sections are the main source of wrong module names.** Six of the ten `Harness.*` names are in these sections (`card-lifecycle.md:329`, `validation-and-review.md:112-117`, `security-and-policy.md:85`, `ui-and-operations.md:86`). The guides' own README says: "For the details of a module's API, read its docs" (`guides/README.md:7`). **Proposal:** delete the five "Under the Hood" sections; a guide names a folder of `lib/` at most.
5. **The ubiquitous language holds about 115 terms; about 45 name things that exist.** The shared rule says "A standard computer-science term needs no entry. Put lower-level details of one function in the code documentation, not in the list" (dendral/guides `ubiquitous-language.md:16-17`). Terms such as `TokenSigner`, `RootSecretKeeper`, `TechLeadTokenWriter`, `EngineerUser`, `FactReader`, `Trace`, `Hand list`, `Delivered` and `Gap` (`ubiquitous-language.md:24-25, 54-59, 86-88, 148`) have no module and no Card ([Part 5](#part-5-the-ubiquitous-language)). **Proposal:** keep a term only when a guide paragraph that is built uses it. Cut to about 50 terms.
6. **One Clock, one description.** The guide says the Clock Sensor "reads the system time once each second" (`loop-and-state.md:70`, `:100`). The code sends one `Clock` Fact at the end of each Poller pass (`clock.ex:5-6, 21`), and the API reads `Clock.now/0` on demand (ADR 0034, item 7). The 30-line library evaluation of `Periodic` (`loop-and-state.md:156-169`) is a decision record, not a guide. **Proposal:** write the Clock as it is, and move the library text to a decision record.
7. **Three Credo exceptions in three days show that the 10-dependency limit shapes code the wrong way.** ADR 0024 item 6, [CommandModules lists Commands](docs/decisions/20261204204345-command-modules-lists-commands.md), [code review never loops](docs/decisions/20261204205500-code-review-never-loops.md) (for `core.ex`), ADR 0028 "Departures" (`Deploy.Decision`) and [the Engineer ends with its work](docs/decisions/20261204162842-engineer-ends-with-its-work.md) ("CommandModules does not name the Scope ... to stay within Credo's 10") each work around the limit. **Proposal:** exclude every module whose only job is a list by one pattern, or raise the limit to 15 and keep the review ([Part 7](#part-7-changing-code)).
8. **Oban keeps every job forever, against the Oban standard.** `unique: [period: :infinity]` with `plugins: []` and "No Pruner ... ObanUniqueJob keeps every job" (`oban_unique_job.ex:16`, `config/config.exs:16, 22`). Oban's Pruner doc: "Pruning is critical for maintaining table size and continued responsive job processing. It is recommended for all production applications" ([Oban.Pruner](https://oban.hexdocs.pm/Oban.Pruner.html)). The table holds 361 jobs after 4 days (query below); Capacity rule 1 asks for a bound. **Proposal:** prune the jobs of a Card when the StateKeeper deletes its `card_states` row at Done ([Part 2](#part-2-signal-loop-and-state)).
9. **The guides say "Velocity"; the goals say "Speed".** Five guides name the goal "Velocity" (`card-lifecycle.md:9`, `security-and-policy.md:11`, `tool-policy.md:8`, `ui-and-operations.md:11`, `validation-and-review.md:9`). `goals.md` names "Speed", and ADR 0030 item 5 says the guides use the Owner's names. One search-and-replace.
10. **The Roadmap names one Card three ways.** `ROADMAP.md:28` writes "Card 8, the EngineerState Sensor ... (conductor#121, Draft)", and the tool policy guide writes "Card 8" (`tool-policy.md:111`), while the Card is card 121: Conductor knows from the Engineer's hooks if it is working, idle or asking, with no state file (the EngineerState Sensor). The shared rule is one name for each thing ([Part 10](#part-10-roadmap)).

The parts follow, most important first: the architecture guides, then the ubiquitous language, then the decision log and the roadmap.

---

## Part 1: Card Lifecycle

`guides/architecture/card-lifecycle.md`, 328 lines.

### 1. The goals the design serves

- **Reliability.** The Stage is a pure function of the Facts (`card-lifecycle.md:24`). A restart gives the same Stage (ADR 0011). This is the strongest idea of the design, and the code keeps it (`state_keeper.ex:3-5`).
- **Speed.** Cheapest CheckStep first, stop at the first Fail (`:32`). The Fresh Start and TellEngineer get a stopped Card moving with no person (`:268-290`). The database shows it works: the 11 Stops of Cause `ci-failed` lasted 0.1 minutes on average (query: `select cause, avg(minutes) from stops group by cause`).
- **Legibility.** Four Stages, three Transitions, one table each (`:158-210`).

### 2. Where a simpler design exists, and what it removes

- **Remove the five repeated rows of `ReviewToDone`.** Rows 1, 3, 4, 7 and 8 of `ReviewToDone` (`:199-206`) repeat rows 1, 2, 4, 8 and 10 of `BuildToReview` (`:182-191`). The walk already stopped at `BuildToReview` when any of them fails (`:24`). The text at `:212` even says so: a failed `BuildToReview` CheckStep "shows the Card in Build". Removing them leaves `ReviewToDone` with the five CheckSteps that are new in Review, and shortens the Mermaid graph (`:93-115`) by half.
- **Remove section 4's marker machinery** (`:229-266`): "fix tried" markers, the MarkerWriter, the try count, Out of budget and Escalate. Not one is built. ADR 0015 rejected the markers for the Fresh Start: "a failed commit is a Fact that the GitHost Sensor reads already". The code review budget counts reviews, not markers ([code review never loops](docs/decisions/20261204205500-code-review-never-loops.md)). And the Owner's rule replaced Escalate: a Stop past its Time budget is a Delay, and a Delay alerts the Owner ([a Delay starts one alert](docs/decisions/20261204204344-a-delay-starts-one-alert.md)). One rule can replace the section: "A fix Command runs once for each new input (its fingerprint). When a Card does not move past its Time budget, it is a Delay, and the Owner acts." This removes `Iteration budget`, `Out of budget`, `Escalate`, `MarkerWriter`, `Hand list` and `Trace` from the ubiquitous language.
- **Remove "Run a CheckStep at Will"** (`:301-305`). It says "a list of Checkstep Commands loads at the start of every TechLead session". No such Command exists (`command_names.ex:10-23`), and the paragraph uses "checkstep" and "the tech lead" in place of the terms. If the Owner wants it, it is a Card, not a guide line.
- **Collapse "The Fresh Start" and "Red CI" into one list.** The two sections (`:268-290`) tell one story in two places: red once, TellEngineer; red twice, Fresh Start; a failed review, Fresh Start. One numbered list of three lines says it. The CommandPicker's moduledoc already states it in 12 lines (`command_picker.ex:7-23`).
- **Remove the walk-through of the Engineer limit and the Building label from section 3** (`:170-174`). The Engineer limit and the Controls page are not built (`ROADMAP.md:46-47`). The Building label text says Conductor "removes the label when the Engineer stops"; the TechLead found that no code removes it (Stop comment on card 171: "no code removes the `Building` label ... but the guide says Conductor removes it", [comment 46800](http://127.0.0.1:3000/dendral/conductor/issues/171#issuecomment-46800)).
- **One rule for the end of an Engineer.** Section 5 (`:315`) says that when the Owner withdraws a Card, Conductor "commits and pushes its unpushed work ... Then the Conductor deletes the Linux user of the Card". Section 4 (`:299`) says the Stop Command "removes the Card's clone, unless the clone holds work that is not pushed". Two rules for one event. The decision record holds the second ([the Engineer ends with its work](docs/decisions/20261204162842-engineer-ends-with-its-work.md)). Keep the second, delete the first.

### 3. Where an agent can misread the design

- **Target and present look the same.** The tables list 17 CheckSteps with no mark of which run. The code runs 8 and tags each Transition with a shortcut to card 122: Each Transition runs every CheckStep of card-lifecycle.md, so a Card moves only when the design says it may (`build_to_review.ex:18`, `review_to_done.ex:18`, `draft_to_build.ex:12`). An agent that reads the guide believes `NoBlockers` or `MasterCurrent` protect the Card. The Stops of Fri 2026-12-04 show the cost: three Stops of cards 108 and 110 came from a pull request behind master after another merge, and the TechLead wrote "Conductor has no Sensor that tells an Engineer that master moved past its PR" ([comment 46221](http://127.0.0.1:3000/dendral/conductor/issues/110#issuecomment-46221), [comment 46194](http://127.0.0.1:3000/dendral/conductor/issues/108#issuecomment-46194)). The guide has `MasterCurrent`, but only in `ReviewToDone` (`:203`), and not built. **Change:** mark each unbuilt row, and move `MasterCurrent` to `BuildToReview`, where the Stops happened.
- **The Mermaid graph (`:40-123`) is 84 lines for what the three tables say.** It repeats the tables, so a change needs two edits, and it drifts: the graph has no `PullRequestMerged`, which the code has (`pull_request_merged.ex`). **Change:** keep the tables, delete the graph, or draw one small graph of the Stages alone.
- **Section 2 says the Stage is computed from Facts; section 5 says the history lives in marker comments** (`:311-314`). An agent cannot tell which is the system of record. The code saves Facts in `card_states` (ADR 0011) and reads one marker, the code review (`marker_reader.ex`). **Change:** say that `card_states` holds the Facts, and the marker comments are a Command's output that a Sensor reads back, like any other Fact.
- **The Owner's two approvals (`:147-156`) are the clearest part.** The correction index shows why: the Owner asked to "remove rules" (ADR 0024). Keep it as the model for the other sections.

### 4. What each change costs, and which goal it can hurt

| Change | Cost | Goal it can hurt |
|---|---|---|
| Remove the repeated `ReviewToDone` rows | One edit. The code never had them. | None. |
| Remove the marker and Escalate design | Loses a documented idea for a per-CheckStep retry count. If a Runner needs a try count later, the Fact that its Command posts can carry it. | Reliability, a little: no second mechanism waits in the text. |
| Mark unbuilt rows | A convention to keep. A test can check it: a marked row must name an open Card. | None. |
| Move `MasterCurrent` to `BuildToReview` | A branch behind master then keeps a Card in Build. The Engineer merges master more often, and CI runs once more for each merge to master. | Speed, a little. Card 161's decision shows the cost of needless CI runs. |
| Delete the big Mermaid graph | The reader loses one picture. | Legibility, a little. |

### 5. Where the design departs from the platform standard

- **A state machine with no saved state** is the departure from the standard Phoenix pattern of a status column. The reason holds: the Stage is a fold over Facts, so a restart cannot lose it (ADR 0011, item 3), and `card_states` is the save point the standard would use.
- **The merge as the fix of a CheckStep** (`PullRequestMerged`, ADR 0003) is unusual, and the reason holds: it keeps "Done" true only after the GitHost reports the merge.
- **The guide is longer than the Phoenix convention for a guide** (328 lines, where `mix phx.new` guides run 50 to 150). The convention of hexdocs is short guides and full moduledocs. The moduledocs of `command_picker.ex` and `state_keeper.ex` already hold the live rules in fewer words.

---

## Part 2: Signal Loop and State

`guides/architecture/loop-and-state.md`, 168 lines.

### 1. The goals the design serves

- **Legibility.** One direction: Sensor, Fact, StateKeeper, Event, CommandPicker, Command (`loop-and-state.md:19-21`). A reader follows one arrow.
- **Reliability.** One writer, the StateKeeper (`:10`, `:98-101`). ObanUniqueJob drops a repeat (`:133`). The code keeps both (`state_keeper.ex:1-5`, `oban_unique_job.ex:14-16`).
- **Reproducibility.** The same Facts give the same Stage after a restart (`:11`, ADR 0011).

### 2. Where a simpler design exists, and what it removes

- **Write the Clock as it is.** The guide says the Clock "reads the system time once each second and sends an Update" (`:70`) and "Each second, the Clock Sensor sends a time Update" (`:100`). The code sends one `Clock` Fact at the end of each Poller pass, every 10 s (`clock.ex:5-6, 21`, `poller_pass.ex:19`), and `Clock.now/0` answers the API on demand (ADR 0034 item 7, tagged a shortcut to card 126: The tool policy closes the gaps of its first build: live grants at a session start, labels by id, and the time from the StateKeeper). One sentence replaces both: "The Clock Sensor sends the time to the StateKeeper at the end of each Poller pass. No other module reads the system clock."
- **Move section 6, "Timers", to a decision record** (`:138-169`, 32 lines). It names `Harness.Check.TimerWarner`, `mix harness.gap_report` and `test/support/gap_scan/timers.ex`, none of which exists in Conductor (`grep -r "Harness\." lib/` finds nothing; `ls lib/mix/tasks` gives `conductor.repair_links.ex` and `conductor.start.ex`). Its library comparison of `Periodic`, Oban Cron, `Quantum` and `:timer.send_interval/2` (`:158-169`) is the Context and Alternatives of a decision record (ADR 0005 item 3 already records the choice). The guide keeps one line: "Every poll loop runs on the Poller."
- **Delete the three small Mermaid graphs** (`:40-62`, `:80-96`, `:107-128`). Each repeats the sentence above it. The graph of section 4 shows "Fingerprints" between the StateKeeper and the Events, which no text explains.
- **Delete the sentence "When a Command reports a result, the StateKeeper timestamps the result Event"** (`:71`). Section 2 says the opposite: "ObanUniqueJob does not report the result of a Command to the StateKeeper. A Sensor sees the change" (`:32`). The code does the second (`oban_unique_job.ex:1-6`). Keep the second.
- **Delete "When a Sensor fails two reads in a row, the Conductor records that Sensor as unreachable" and the timeout Fact** (`:66`). Not built; the Poller pass stops on a Gitea error and the next tick reads again (`poller_pass.ex:4-5`). The code's rule is simpler and already written.

### 3. Where an agent can misread the design

- **The EngineerState Sensor paragraph (`:72`) reads as built.** It describes the push Sensor, the Engineer status `working`, `waiting`, `delayed`, `stopped`, and "It never trusts a status that the Engineer reports about itself". The Sensor is card 121: Conductor knows from the Engineer's hooks if it is working, idle or asking, with no state file (the EngineerState Sensor), in Draft (`ROADMAP.md:28`). The code has an `Engineers` Sensor that reads a state line (`engineers.ex`; ADR 0026 item 3). The tool policy guide itself says "Section 5 waits for the EngineerState Sensor" (`tool-policy.md:14`). **Change:** mark the paragraph with its Card, and name the `Engineers` Sensor that runs today.
- **"Sensors run independently. Each Sensor runs in its own process" (`:66`) is false today.** One Poller pass runs the Board, the Engineers, the GitHost dependencies and the Clock in order, in one process (`poller_pass.ex:16-21`). An agent that trusts the guide designs a Sensor as a GenServer. **Change:** say "One Poller pass runs each pull Sensor in order", and leave the per-process design to a Card if the Owner wants it.
- **"The CommandPicker is a pure function. It picks Commands from Events only" (`:132`) is true, and the code says why it matters** (`command_picker.ex:26-30`: no dot access, no interpolation, no `Enum`, for Lynx). That reason belongs to the guide or to ADR 0023, not only to the moduledoc; an agent that edits the CommandPicker and uses `Enum` breaks the proofs. **Change:** one sentence in the guide: "The CommandPicker stays in the subset of Elixir that Lynx translates (ADR 0023)."

### 4. What each change costs, and which goal it can hurt

| Change | Cost | Goal it can hurt |
|---|---|---|
| Write the Clock as it is | None. The 1-second tick stays possible later. | None. |
| Move Timers to a decision record | One new record of about 30 lines. | None; the record keeps the reasoning. |
| Delete the small graphs | None. | Legibility, a little, for a reader who likes pictures. |
| Mark EngineerState as a Card | One line. | None. |
| Say that one Poller pass runs the Sensors | None. A later Card can split them. | Reliability, none today: the design does not change the code. |

### 5. Where the design departs from the platform standard

- **Oban as a deduplicating outbox, with `period: :infinity` and no Pruner.** `oban_unique_job.ex:16` sets `unique: [period: :infinity, keys: [:card, :command, :fingerprint]]`, and `config/config.exs:16, 22` says "No Pruner and no Cron: ObanUniqueJob keeps every job" with `plugins: []`. Oban's doc for the Pruner says "Pruning is critical for maintaining table size and continued responsive job processing. It is recommended for all production applications", and its default `max_age` is 60 s ([Oban.Pruner](https://oban.hexdocs.pm/Oban.Pruner.html)). The table holds 361 jobs after 4 days (`select count(*) from oban_jobs` gives 361; `min(inserted_at)` 2026-12-01). Capacity rule 1 asks each store for a bound (`capacity.md:22`); the Oban table has none. **Does the reason hold?** In part. The fingerprint of `start_engineer` is `<card>:start_engineer` (ADR 0005 item 2), so the job must stay while the Card is open. It need not stay after the Card is Done: the StateKeeper deletes the Card's `card_states` row at Done (ADR 0011 item 2) and could delete its jobs in the same step. **Proposal:** one remover: the jobs of a Card go when its row goes. Cost: a Card that comes back from Done (a reopened issue) gets a second start; the Stop Command and `running?/1` already guard that case (ADR 0005 item 1).
- **9 `merge_pull_request` jobs are `retryable`** (`select command, state, count(*) from oban_jobs group by 1, 2`). A retryable job retries up to `max_attempts` (20 by default) with backoff. For a merge that the GitHost refuses because the pull request moved, each retry is a wasted call. The design says "Commands are safe to run twice" (`:134`), and the standard fix is to return `{:cancel, reason}` from `perform/1` for a refusal that will not change. The guide can say which Command results end a job.
- **The EventBus hands the API's Commands to ObanUniqueJob** (ADR 0029 item 9), and `Phoenix.PubSub` carries Events to the Displays (ADR 0003 item 3). This is the standard split: PubSub for fan-out, a direct call for the one consumer that must not miss an Event. The reason holds.

---

## Part 3: Modules

`guides/architecture/modules.md`, 139 lines.

### 1. The goals the design serves

- **Legibility.** One folder for each group, one job for each part (`modules.md:7`, `:11`). The folders exist as named (`ls lib/conductor` gives `adapters`, `commands`, `config`, `core`, `inputs`, `runtime`).
- **Reliability.** The `boundary` compiler fails a call across a Boundary (`:8`). `boundaries.ex` turns it on in dev and test only, so a prod build has no `boundary` dependency; that is the standard use.
- **Reproducibility.** `Conductor.Core` holds only pure functions (`:9`, `:54`).

### 2. Where a simpler design exists, and what it removes

- **Delete section 5's "Engineer feedback" list** (`:66-71`). It designs five behaviors: "Immediate updates" typed into the Engineer's session, a Query of every CheckStep, an "All green" prompt with a 5-minute wait and a "not yet" reply, a Delay with a Wake Command, and "No mid-turn prompts". None is built. Three of them contradict later decisions: the Owner's move into Build approves the merge, so Conductor asks the Engineer nothing before a Transition (ADR 0024 item 2); the Wake Command types "Why did you stop?" (`ubiquitous-language.md:147`) while ADR 0026 says a Stop starts no Command; and TellEngineer types during a turn and lets a busy Engineer read it after (ADR 0020 item 5), against "No mid-turn prompts". Removing the list removes `Wake Command`, `Delivered`, `Waiting` and `Delayed` (the Engineer status) from the ubiquitous language, or moves them to card 121.
- **Delete the Telemetry item and the TimeBudgetSetter** (`:87`). `lib/conductor/runtime/telemetry/` does not exist (`ls lib/conductor/runtime`); `lib/conductor_web/telemetry.ex` is the Phoenix default. The Time budgets are fixed values in `Conductor.Core.Stops` ([a Delay starts one alert](docs/decisions/20261204204344-a-delay-starts-one-alert.md), item 1), and card 94: The TechLead reads the Punch list of Stops through the API, and Conductor sets the merge time budget from its own merge history, owns the change. One line in the Card is enough.
- **Delete the Coolify and Activepieces Adapters** (`:104-105`) until a Card builds one. `ls lib/conductor/adapters` gives `engineer`, `git_host`, `reviewer`, `shell`. The decision on the Delay alert records that "the Mailer has no adapter, and the Activepieces URL is not set".
- **Delete section 10, "Where the Rest Lives"** (`:131-139`). `credo/checks/` and `test/architecture/` are standard folders; item 5 lists six fitness functions, of which `ls test/architecture` finds two (`fingerprint_lists_test.exs`, `only_state_keeper_stores_test.exs`) and four others not named. Item 7 says `guides/` "build `/docs`"; the README says `mix docs` builds them into `priv/static/docs` (`README.md:9`). A folder list needs no guide.
- **Shorten the Fingerprinter item** (`:74`). The hash recipe (CRLF, trailing spaces, canonical JSON, SHA-256, `v1:<hex>`) is the moduledoc of `fingerprinter.ex` and ADR 0021 item 2. The guide keeps: "The Fingerprinter hashes the Facts that a CheckStep names, so a saved result is reused while they stay the same."

### 3. Where an agent can misread the design

- **The CheckSteps folder.** The guide says "One module per CheckStep (such as `file_conflicts_clear.ex`)" (`:59`). No such file exists, and no CheckStep of that name is in the tables of Card Lifecycle. An agent that searches for it finds nothing and doubts the folder. **Change:** name a real one, `ci_green.ex`.
- **The Runner template (`:61-64`) says the Command "posts the result on the Card or its pull request. The GitHost Sensor reads that post as a Fact".** The one Runner that exists works this way (the code review: `review_code.ex` posts a marker, `marker_reader.ex` reads it, [code review never loops](docs/decisions/20261204205500-code-review-never-loops.md)). This paragraph is right and is the pattern to copy. **Change:** name the code review as the example, so an agent copies a working module.
- **The two sentences on `Conductor.Prompts`** (`:120-127`) are the model: short, the Owner's words (the commit `fb9250d`: "Section 9 of the modules guide uses the Owner's text"). The corrections index records the earlier version as "Claude-speak in a guide (REPEATED; tech lead, 2026-12-01): the conductor#34 PR added section 9 of `guides/architecture/modules.md` in machine shorthand". The rewrite worked. Measure the other sections against section 9.
- **The GitHost Sensor item (`:21`) says it "Reads comments, pull requests, CI status, and the dependencies of the open Cards".** The Board Sensor item (`:22`) says "Reads the Owner's moves on the Board". ADR 0031 and the Poller pass show that the Board Sensor also reads each Card's pull request first (ADR 0031 item 2), so the two Sensors overlap in the code. An agent cannot tell which Sensor to extend for a new Fact. **Change:** one sentence on the split: "The Board Sensor reads the Cards of the Board and their pull requests; the GitHost Sensor reads comments and dependencies."

### 4. What each change costs, and which goal it can hurt

| Change | Cost | Goal it can hurt |
|---|---|---|
| Delete the Engineer feedback list | Loses a design the Owner may want later. A Card can hold it. | None today; the list contradicts three decisions. |
| Delete Telemetry and the TimeBudgetSetter | None. Card 94 holds the idea. | None. |
| Delete unbuilt Adapters | None. | None. |
| Delete section 10 | None. | None. |
| Name the code review as the Runner example | One edit. | None. |

### 5. Where the design departs from the platform standard

- **Hexagonal architecture with the `boundary` library** is a known Elixir pattern (Saša Jurić's `boundary`). The reason holds, and the compiler enforces it.
- **A Command module for each Command, run through one Oban worker with a clause for each name** (`oban_unique_job.ex:63-67`) departs from the Oban standard of one worker module for each job. The reason, "no job text becomes an atom" (ADR 0023 item 6), holds, and the standard alternative (`Oban.Worker` for each Command) would give Oban's uniqueness for each worker for free. Either is fine; the guide should say which one and why in one line, because `modules.md:41` says "`ObanUniqueJob` runs every Command" without the reason.
- **Core reads config at compile time** (`Application.compile_env!` in `Conductor.Core.Approval`, ADR 0037 item 3) to stay pure. That is the standard way to keep a pure module configurable, and the reason holds. The guide does not say it; one line in section 5 saves the next Engineer a search.

---

## Part 4: Boundary

`guides/architecture/boundary.md`, 56 lines.

### 1. The goals the design serves

- **Reliability and Legibility.** Every way in is the API or a pull Sensor; every way out is a Command (`boundary.md:7-8`). Thirteen rules, each with its check (`:28-40`, `:44-57`).

### 2. Where a simpler design exists, and what it removes

- **Thirteen rules say five things.** Rules 1, 2, 10 and 12 say: everything enters through the API, and the API proves and authorizes each caller. Rules 3, 4 and 8 say: only a Sensor reads the OutsideWorld, and the Clock is a Sensor. Rules 5 and 9 say: only a Command changes the OutsideWorld, and Core calls nothing. Rules 6 and 11 say: only the StateKeeper records Facts and calls `Repo`. Rules 7 and 13 are special cases (the Displays, the CheckSteps). **Proposal:** five rules, each with its one check. An agent recalls five rules; it looks up thirteen.
- **Delete the paragraph on the audit of Sun 2026-11-22** (`:22`). It names "ten Facts that came from Conductor's own database writes" in the harness, before Conductor had a StateKeeper. It is history, and history goes in a decision record.
- **Rule 12, "Each Actor exposes one public function for each action, and that function has one implementation"** (`:39`), is the `mix_unused` rule of Changing Code (ADR 0019) said a second way. One place is enough.

### 3. Where an agent can misread the design

- **Rule 10 says the Owner and the TechLead use "no direct reads of Conductor files or database"** (`:37`). Card 145 itself needed an exception ("This is a one-time exception to boundary rule 10, for diagnosis only"). The rule is right for a running system and wrong for a diagnosis. **Change:** add "A read-only copy of the database is not the running system."
- **"Credo fails the build when any module outside the Clock Sensor reads the system clock (`harness#483`)"** (`:51`) names a harness Card for a Conductor check. The check exists (`credo/checks/only_clock_reads_time.ex`). **Change:** drop the Card reference.
- **The "How Conductor Keeps the Rules" section (`:44-57`) is the most useful text of the guides for an agent**: each rule names its check. Keep it, and apply the same form to the other guides (Capacity has it; Card Lifecycle has none).

### 4. What each change costs, and which goal it can hurt

| Change | Cost | Goal it can hurt |
|---|---|---|
| Five rules in place of thirteen | The rule numbers change, and other guides cite them by number (`loop-and-state.md:30, 38`, `modules.md:41, 54, 59`, `security-and-policy.md:15`, `capacity.md:24`). One pass of edits. | Legibility, during the edit. |
| Delete the audit paragraph | None. | None. |

### 5. Where the design departs from the platform standard

- **No Erlang distribution** (`:55`) is a sound default for a single-node app and the reason holds.
- **The `boundary` compiler and custom Credo checks** are standard Elixir tools. `test/architecture/` as fitness functions is standard too. No departure.

