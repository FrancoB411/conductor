# Conductor Design Review, Pass 1

Fable wrote this file for [card 145: The Owner sees where Conductor's design can be simpler or better for its four goals, so agents follow it more easily](https://git.dendral.net/dendral/conductor/issues/145), on Fri 2026-12-04, at `origin/master` a7171c6. Each change below is a proposal for the Owner, not a decision. A proposal that removes text is listed before one that adds text.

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
11. **Each guide quotes the one Owner rule it serves.** The records that agents follow best hold the Owner's words: "We should remove rules" (ADR 0024), "Everything that stops a Card is a bug" (ADR 0026), "Just do it the way a log does it" ([timestamp decision names](docs/decisions/20261204143036-timestamp-decision-names.md)). The guides hold none of them. One line in each "Purpose and Goals" gives an agent the why to measure a change against ([Part 11](#part-11-the-decision-log)).
12. **Fewer decision records, and the guide as their index.** 51 records in 7 days; seven of them record an Engineer's build choice with no alternative weighed, and a rule's history is spread over "Status" lines that patch each other (ADR 0009, 0028, 0038 and the prod release record for one Deploy). **Proposal:** a record needs an Owner's decision or a rejected alternative; each guide section links the one record that holds its current rule ([Part 11](#part-11-the-decision-log)).

The parts follow, most important first: the architecture guides, then the ubiquitous language, then the roadmap and the decision log.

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
- **Remove the walk-through of the Engineer limit and the Building label from section 3** (`:170-174`). The Engineer limit and the Controls page are not built (`ROADMAP.md:46-47`). The Building label text says Conductor "removes the label when the Engineer stops"; the TechLead found that no code removes it (Stop comment on card 171: "no code removes the `Building` label ... but the guide says Conductor removes it", [comment 46800](https://git.dendral.net/dendral/conductor/issues/171#issuecomment-46800)).
- **One rule for the end of an Engineer.** Section 5 (`:315`) says that when the Owner withdraws a Card, Conductor "commits and pushes its unpushed work ... Then the Conductor deletes the Linux user of the Card". Section 4 (`:299`) says the Stop Command "removes the Card's clone, unless the clone holds work that is not pushed". Two rules for one event. The decision record holds the second ([the Engineer ends with its work](docs/decisions/20261204162842-engineer-ends-with-its-work.md)). Keep the second, delete the first.

### 3. Where an agent can misread the design

- **Target and present look the same.** The tables list 17 CheckSteps with no mark of which run. The code runs 8 and tags each Transition with a shortcut to card 122: Each Transition runs every CheckStep of card-lifecycle.md, so a Card moves only when the design says it may (`build_to_review.ex:18`, `review_to_done.ex:18`, `draft_to_build.ex:12`). An agent that reads the guide believes `NoBlockers` or `MasterCurrent` protect the Card. The Stops of Fri 2026-12-04 show the cost: three Stops of cards 108 and 110 came from a pull request behind master after another merge, and the TechLead wrote "Conductor has no Sensor that tells an Engineer that master moved past its PR" ([comment 46221](https://git.dendral.net/dendral/conductor/issues/110#issuecomment-46221), [comment 46194](https://git.dendral.net/dendral/conductor/issues/108#issuecomment-46194)). The guide has `MasterCurrent`, but only in `ReviewToDone` (`:203`), and not built. **Change:** mark each unbuilt row, and move `MasterCurrent` to `BuildToReview`, where the Stops happened.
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

---

## Part 5: The Ubiquitous Language

`guides/ubiquitous-language.md`, 162 lines, about 115 terms.

### 1. The goals the design serves

- **Legibility.** One word for each concept, so an agent and the Owner mean the same thing (`ubiquitous-language.md:7-9`; the shared rule 1). The corrections index shows the need: "no through line and no ubiquitous language (REPEATED; tech lead, 2026-12-01)", "shorthand pidgin and no ubiquitous language (2026-11-29)", "explained one thing three times before using the ubiquitous language (REPEATED; 2026-12-02)".
- **Reliability.** The code is named after the list (shared rule 3). The Command names of `command_names.ex` match the list's Commands.

### 2. Where a simpler design exists, and what it removes

The shared guide says what belongs in the list: a word that "a guide or a diagram uses ... as a name of a part or a thing of the project", not "a standard computer-science term", and not "lower-level details of one function" (dendral/guides `ubiquitous-language.md:15-17`). Measured against that, four groups can go:

- **Terms of parts that no Card builds.** `Target design` and `Gap` (`:24-25`): no test has a `:gap` tag and no `mix harness.gap_report` exists (`grep -rn ":gap" test/` finds nothing; `ls lib/mix/tasks`). `TokenSigner`, `RootSecretKeeper`, `TechLeadTokenWriter`, `EngineerUser` (`:54-59`): the code has `Conductor.Tokens` and nothing else of these names (`grep -rn "TokenSigner\|RootSecretKeeper\|TechLeadTokenWriter\|EngineerUser" lib/` finds nothing). `RootSecretKeeper` also contradicts ADR 0029 item 5, "A secret in memory signs each token. No file holds it", and the newer decision that `make start` keeps `~/conductor/secret-key-base` ([Conductor runs as a prod release](docs/decisions/20261204221606-conductor-runs-as-a-prod-release.md), item 5). `FactReader`, `Trace`, `Hand list`, `Decision` (`:85-88`): no module, no guide section but this list. `Telemetry` (`:96`), `TokenCounter` (`:62`), `Goals` Sensor, `Helpers` (`:89`): see Part 3. `Wake Command`, `Delivered`, `Waiting`, `Delayed` as an Engineer status (`:137-138, 147-148`): see Part 3. `Escalate`, `Iteration budget`, `Out of budget` (`:117, 123-124`): see Part 1. `Epic`, `Epic test` (`:108-109`): no code names an Epic (`grep -rn "Epic" lib/` finds nothing). `Expand`, `Contract`, `Warning` (`:160-162`): the shared changing-code guide defines them. About 30 terms.
- **Standard computer-science terms.** `Webhook` (`:67`), `Query` as "a request to read data" (`:68`), `Storage` (`:95`), `Account`, `Role`, `Scope` (`:38`, which already only link elsewhere). The entry for `Query` keeps one useful line: "Never use 'query' alone for an Ecto query."
- **Entries that hold a rule, not a definition.** `Fingerprint` (`:83`) holds four sentences of rules on StartEngineer and TellEngineer that Card Lifecycle holds too. `Stop Command` (`:127`) holds the `/exit` and the clone rule of the decision record. `Start command` (`:94`) holds the `tmux` session and the Lock rule. `Poller` (`:93`) names `BOARD_POLLER_ENABLED=true`. Each keeps one sentence and a link.
- **The 17 CheckStep names as one entry** (`:133`). The Card Lifecycle tables are their definition. Keep the entry as a link only, or delete it.

After the cut, about 50 terms stay: the Roles, the Boundary parts that exist (API, Authenticator, Authorizer, Sensor, Adapter), the messages (Command, Fact, Event), the Core parts (StateKeeper, EventBus, CommandPicker, ObanUniqueJob, Fingerprint, Fingerprinter), the lifecycle (Card, Stage, the four Stages, Transition, Walk, Check, CheckStep, Pass, Fail, fix), the Engineer words (Fresh Start, TellEngineer, Stop Command, Off the Board, FailedCommits), the Stops (Stop, Cause, Wait, Delay, Time budget, To-do list, Now label), the copies (Blue, Green, Deploy, Standby, Lock, RollBack), and the labels (Building, Irreversible).

### 3. Where an agent can misread the design

- **A term that names an unbuilt part looks like a module to import.** An agent that reads `FactReader` as "the one module through which a Decision written in Elixir reads the Facts" (`:86`) looks for it, then writes it. The correction "name things by what they do" (index, 2026-11-09) is about this list's job; a name for a thing that does nothing misleads twice.
- **Two words for the Engineer's Stop.** `Stop` (`:139`) is "one time a Card does not move"; `Stop Command` (`:127`) is "the Command `stop_engineer`". A reader who sees "the Stop" in Card Lifecycle section 4 ("The end of an Engineer", `card-lifecycle.md:297`) cannot tell which one. The database shows the first sense dominates (122 Stops in `stops`); the Command ran 15 times (`select command, count(*) from oban_jobs`). **Change:** rename the Command `EndEngineer` ("ends" is the word the guide already uses: "Conductor ends its Engineer", `card-lifecycle.md:294`), or keep `stop_engineer` in code and write "the Stop Command" only with the article. The first is cleaner and costs one rename in `command_names.ex`, `stop_engineer.ex` and the guide.
- **`Poller` vs. `Pull Sensor` vs. "reconcile".** The list has `Poller` (`:93`: "Runs the board reconcile every 10 s") and `Pull Sensor` (`:51`), and the decision records say "the reconcile" (ADR 0005, 0011, 0031). The word "reconcile" is in no list. Shared rule 5 says to flag it as `MISSING`. **Change:** write "Poller pass" everywhere (the code already has `PollerPass`), and delete "reconcile".
- **`Update` vs. `Fact`.** `Update` (`:75`) is "one change that a Sensor sends to the StateKeeper"; `Fact` (`:69`) is "one value about a Card ... A Sensor sends each Fact". Two names for the same message; the code has `StateKeeper.update(%Clock{...})` where the argument is a Fact struct (`clock.ex:21`). **Change:** delete `Update`.
- **`Walk` (`:107`) and "the walk" in the code are one thing, but the guide also says "Stage walk" (`card-lifecycle.md:324`) and "the pass" (`loop-and-state.md:144`).** One word.
- **The header says "Terms" and then "Conductor" as the first group with three unrelated entries** (`:20-26`). An agent reading top-down meets `Target design` and `Gap` first, two unbuilt ideas. Move `Conductor` the Actor to the top, alone.

### 4. What each change costs, and which goal it can hurt

| Change | Cost | Goal it can hurt |
|---|---|---|
| Cut about 65 terms | Each deleted term that a guide still uses must leave the guide too, or be marked `MISSING`. The Part 1 to 3 deletions remove most of those uses. One pass over the guides. | Legibility, if a term the Owner uses in chat goes. Keep the Owner's words (Stop, Delay, Fresh Start, Irreversible). |
| Rename `stop_engineer` to `end_engineer` | A rename in three files and a migration note: a queued `stop_engineer` job after a Deploy has no clause (the same case as `review_code` in [code review never loops](docs/decisions/20261204205500-code-review-never-loops.md), Consequences). | Reliability, for one Deploy. |
| Delete `Update` and "reconcile" | Edits in the decision records are forbidden (old records stay as written). Add a line to this list: "reconcile (old records): the Poller pass." | None. |

### 5. Where the design departs from the platform standard

- **A project glossary** is standard Domain-Driven Design. The departure is size: the list runs 162 lines, longer than any one guide but Card Lifecycle. The shared guide's rule 4 is the standard to apply.
- **The Actor and Thing tags** on each entry are not standard but cheap, and they help the Actor-performs-action rule of the communication guide. Keep them.

---

## Part 6: Validation and Review

`guides/architecture/validation-and-review.md`, 116 lines.

### 1. The goals the design serves

- **Speed and Reliability.** Cheap checks first; a review before the merge that "cannot loop" (`validation-and-review.md:9-10`, `:68-78`). Section 5 is new (card 165: Conductor reviews each Card's pull request against its Card and the guides before it merges, and the review never loops) and the code follows it (`code_review.ex`, `review_code.ex`).

### 2. Where a simpler design exists, and what it removes

- **Delete sections 2, 3 (item 3) and 4** (`:15-30`, `:39`, `:47-62`). Card validation (syntactic and semantic), the `edit-card` Command, the design review with `blocking`, `advice`, `design`, `completeness` and `self-made` tags: none exists in Conductor (`SpecValid` is not built, `ROADMAP.md:45`; `CommandNames` has no `edit_card`; `ls lib/conductor/core` has no validator). Section 8 even names `Harness.Card.Validator`, `Harness.Commands.EditCard`, `Harness.Commands.DesignReviewer` (`:112-115`): harness modules in a Conductor guide. Section 4 is written for a person ("Post your reply in a decisions comment"), not for Conductor. The guide becomes section 5, section 6 and one line on validation: "The `SpecValid` CheckStep of `DraftToBuild` validates the Card spec (card 122)".
- **Delete section 7, "Testing Rules for AI Steps"** (`:99-104`). The rule ("tests check only what the harness controls: the instructions it gives an AI, and how it handles a recorded answer") is universal, and the corrections index records it as a rule of every repo ("no-deterministic-tests-of-ai", 2026-11-09). It belongs in the testing guide of dendral/guides, once.
- **Delete "Once a week, Conductor reads every Score row to find code to refactor"** (`:85`). No Card, no job.
- **Delete the "Under the Hood" section 8** (`:108-117`), as in Part 1.

### 3. Where an agent can misread the design

- **Section 5's eight rules are the clearest new design text in the repo**, with the decision record beside them. One thing is hard to follow: "A failed review returns the Card to Build. Conductor records Fail for the `ReviewNotFailed` CheckStep" (`:76`) and `CodeReviewPassed` "allows 2 fix tries, so at most 3 reviews" (`:77`). Two CheckSteps in two Transitions read one Fact for one review. An agent asks why both exist. The code's answer is in `build_to_review.ex:16-17` ("A failed code review of the newest commit keeps the Card in Build"). **Change:** one sentence in the guide: "`ReviewNotFailed` (in `BuildToReview`) sends the Card back to Build on a failed review; `CodeReviewPassed` (in `ReviewToDone`) runs the review and holds the merge."
- **Section 6 says the format check uses `scripts/check-shortcut-tags.sh` and the fix check `NoShortcuts` "is a Runner. A Command searches the target repo"** (`:93-94`), then section 8 says "The fix check `NoShortcuts` is not built yet" (`:117`). A reader of section 6 alone does not learn that. **Change:** mark the fix check as unbuilt in section 6, where the rule is.

### 4. What each change costs, and which goal it can hurt

| Change | Cost | Goal it can hurt |
|---|---|---|
| Delete sections 2, 4, 7 and 8 | The design review text is a good process for a person; it can live in dendral/guides if the Owner uses it. | None for Conductor. |
| Mark `NoShortcuts` as unbuilt | One line. | None. |

### 5. Where the design departs from the platform standard

- **One bounded review call with a closed checklist and a citation check** (`:70-75`) departs from the common "AI reviewer posts free comments" pattern on purpose, and the record gives the evidence (five harness rounds; [code review never loops](docs/decisions/20261204205500-code-review-never-loops.md), Context). The reason holds.
- **A review marker in a Gitea comment as the Fact** is the Runner pattern of Part 3. Standard for this design.

---

## Part 7: Changing Code

`guides/architecture/changing-code.md`, 83 lines.

### 1. The goals the design serves

- **Legibility.** Three checks find copied code, a module with two jobs and dead code, so the Owner "does not have to find it by eye" (`changing-code.md:14`). The Owner asked for each (ADR 0006, 0016, 0019).
- **Reliability.** Expand and Contract, and "a migration only adds" (`:36-55`).

### 2. Where a simpler design exists, and what it removes

- **One exclusion rule for the dependency check, in place of seven file names.** `changing-code.md:22` lists seven excluded files and cites three decision records for them. Three more decisions worked around the limit in code: `Deploy.Decision` split off "because Credo limits each module to 10 dependencies" (ADR 0028, Departures), `CommandModules` "does not name the Scope ... so CommandModules stays within Credo's 10" ([the Engineer ends with its work](docs/decisions/20261204162842-engineer-ends-with-its-work.md)), and `core.ex` ([code review never loops](docs/decisions/20261204205500-code-review-never-loops.md)). The Owner's goal was "a module with too many jobs" (`:20`). A module that lists Commands has one job. **Proposal:** either exclude by one rule, "a module whose functions only list or map modules", or raise the limit to 15. Each new Command today needs a decision record for a Credo exception; that is the cost the Owner called "additional code and moving parts to maintain" in another case ([timestamp decision names](docs/decisions/20261204143036-timestamp-decision-names.md)).
- **Delete the paragraph on `mix_unused` in `dev` only** (`:28`) from the guide; keep it in ADR 0019, where it is. The guide keeps the rule: a public function of `lib/` needs a caller in `lib/`, or a reason on the `unused` list.
- **Shorten "Choosing the Check Tool at the Boundary"** (`:68-83`). It names three Credo checks (`OnlyClockUpdatesTime`, `OnlyClockReadsTime`, `NoNowOption`), of which one exists (`ls credo/checks` gives `calls.ex`, `no_dynamic_call.ex`, `no_message_to_other_process.ex`, `only_clock_reads_time.ex`, `scope_first.ex`). Two sentences do the job: "`boundary` guards a call between parts. Credo guards a pattern inside a file."

### 3. Where an agent can misread the design

- **The Expand and Contract text is in three places.** The shared guide (`dendral/guides changing-code.md:22-47`), this guide's section (`:34-55`), and this guide's section on CheckSteps (`:59-64`). The second repeats the first's rule with Conductor's data; the third repeats the first's "Expand and Contract for a New Check". An agent reads the same rule three times with small differences. **Change:** the Conductor guide keeps only its list of saved data and outside callers (`:40-42`) and the migration rule (`:44-49`); everything else is a link.
- **The migration rule changed twice in one day** (ADR 0038, then [Conductor runs as a prod release](docs/decisions/20261204221606-conductor-runs-as-a-prod-release.md)), and the guide's text (`:44-49`) matches the newest. Good. The corrections index records the cost of the first design: "the tech lead's own architecture made a deploy bug possible (tech lead, 2026-12-04, 4:40 PM EST): ... `mix phx.server` in MIX_ENV=dev ... A card with a migration (conductor#83) then failed every deploy". The fix is the platform standard (Part 9).

### 4. What each change costs, and which goal it can hurt

| Change | Cost | Goal it can hurt |
|---|---|---|
| One exclusion rule or a limit of 15 | A `.credo.exs` change and one record. A module could then grow to 15 dependencies unseen. | Legibility, a little. The Owner's review still reads each pull request. |
| Link instead of repeat Expand and Contract | None. | None. |

### 5. Where the design departs from the platform standard

- **`DuplicatedCode` at mass 20** (ADR 0017) and **`ModuleDependencies` at 10** (ADR 0006) are stricter than Credo's defaults (40 and 10 with no exclusions). The first holds: the Owner measured copies and set the lowest limit that passes ordinary test pipelines. The second costs a decision record for each list module; see above.
- **`mix_unused` as a build failure** (ADR 0019) is uncommon and the reason holds (test helpers in `lib/`, ADR 0016). The `dev`-only compile is the right workaround for its limits.

---

## Part 8: Security and Policy, and the Tool Policy

`guides/architecture/security-and-policy.md`, 84 lines; `guides/architecture/tool-policy.md`, 118 lines.

### 1. The goals the design serves

- **Reliability.** One Lock, one working copy (`security-and-policy.md:9`, `:53-60`). Proof first, then permission (ADR 0029 item 2).
- **Legibility.** One Authenticator at the API, one Authorizer with one LetMe policy (`:10`, `:28`). The tool policy's deny rules are rules of the same policy (`tool-policy.md:20-23`).
- **Speed.** A refusal names its tool, so the session's next try works (`tool-policy.md:8`).

### 2. Where a simpler design exists, and what it removes

- **Merge the two guides.** The tool policy is section 2 items 5 and 6 of Security and Policy, told again in 118 lines. Sections 1 to 4 of the tool policy are built (`tool-policy.md:13`); section 5 is not (`:111`). The merged guide keeps: the rule (one policy, deny rules with a `use` line), the Adapter writes the session's settings, the hook asks the API, the Owner grants in one line. About 40 lines. The details of the hook script, the ports, the 2-second wait and the three grant forms are moduledocs and ADR 0034.
- **Delete the lines that describe the one-Linux-user limit as a design** (`security-and-policy.md:43-44`, "One Linux user for each Card. Conductor creates a Linux user for each Card (`card-<repo>-<n>`)"; "Conductor removes the Linux user when it stops the Engineer"). Card 107: Each Card's Engineer runs as its own Linux user, so no Engineer can read or forge another Card's token, is open (`ROADMAP-GRAPH.md:28`). ADR 0029's Consequences say the opposite is true today: "Every Engineer can read every token file ... The Owner accepts this limit until then". The guide says the strong thing; the record says the weak thing. The guide must say the weak thing until card 107 ships.
- **Delete "A secret in memory signs every token. No file holds it"** (`:45`). [Conductor runs as a prod release](docs/decisions/20261204221606-conductor-runs-as-a-prod-release.md) item 5 keeps the key in `~/conductor/secret-key-base`, mode 600.
- **Delete the grants section's duplicate** (`:64-74`, "Owner Steps and Grants") and keep the one definition in the tool policy section.

### 3. Where an agent can misread the design

- **Section 2 (`:30-35`) lists six numbered steps that mix the Authenticator and the Authorizer, in no order of execution.** Step 2 "finds the Account from the kernel", step 4 "checks the token", step 3 "checks the Role" between them. ADR 0029 item 3 gives the real order in four lines. **Change:** use the ADR's four lines.
- **Grants exist in the design and never ran.** The `grants` table has 0 rows and `grant_uses` 0 rows (`select count(*) from grants; select count(*) from grant_uses`). The tool policy guide spends 30 lines on them (`tool-policy.md:79-107`). Not wrong, but an agent weighs the text by its length. **Change:** shorten to the rule and the three line forms.
- **The `Delay` label and the Stops are in UI and Operations, but the "to-do list" that the tool policy and Security mention is in three guides.** See Part 9.

### 4. What each change costs, and which goal it can hurt

| Change | Cost | Goal it can hurt |
|---|---|---|
| Merge the two guides | Links from decision records and Cards to `tool-policy.md` break. Keep the file as one line that links the merged section, or keep both names with anchors. | Legibility, during the move. |
| Say the weak thing about Linux users | None. It is true. | None. |

### 5. Where the design departs from the platform standard

- **Phoenix scopes plus LetMe** (ADR 0002) is the Phoenix 1.8 standard for the Scope and a known library for the policy. The reason holds.
- **Authentication by `/proc/net/tcp`** (ADR 0029 item 3) is not a Phoenix pattern. The record names the alternatives and the limit. Card 107 and a Unix socket are the standard end; the reason holds until then.
- **Claude Code settings written by an Adapter** (ADR 0034) is tool-specific, and the guide isolates it in one Adapter module (`tool-policy.md:62-63`). Standard for an anti-corruption layer.

---

## Part 9: UI and Operations, and Capacity

`guides/architecture/ui-and-operations.md`, 89 lines; `guides/architecture/capacity.md`, 40 lines.

### 1. The goals the design serves

- **Reliability.** Blue and Green copies, a smoke test, one Lock (`ui-and-operations.md:40-67`). Every store has a bound and a remover (`capacity.md:20-27`).
- **Legibility.** Displays show the Owner the state (`ui-and-operations.md:9`). Today the Board's labels do this (`:25`).

### 2. Where a simpler design exists, and what it removes

- **Delete sections 2 and 3 of UI and Operations** (`ui-and-operations.md:16-37`) except the paragraph on the Board labels (`:25`). The Progress page, its three views, the Controls page and the TokenCounter are not built (`lib/conductor_web/` has no `live/` folder, only the Phoenix default controllers; `ROADMAP.md:47`; the Progress page's Card is named only as "conductor#182" in the decision on Delays). What is built is the paragraph at `:25`: the `Now:` labels, the `Delay` label and the `to_do` Query. That paragraph is the design today, and it is the one an agent must read.
- **Delete the Mermaid graph of the Deploy** (`:44-60`). It shows Green deploying to Blue and a RollBack to Green, and names RollBack, which is not built (`:65`, `ROADMAP.md:21`). The five numbered steps below it (`:62-66`) are right and enough.
- **Delete section 5, "CI Checks and Code Boundaries"** (`:70-78`). It repeats Boundary's "How Conductor Keeps the Rules" and Changing Code, and adds a claim that is false: "Rule and term parity: Tests verify that every term in `guides/ubiquitous-language.md` matches the diagrams" (`:78`). No such test exists (`ls test/architecture`).
- **Delete "Under the Hood"** (`:82-89`): `HarnessWeb.ProgressPageBuilder`, `Harness.Card.ToDoListBuilder`, `Harness.Card.Rules.label/1` are harness modules.
- **Capacity: keep as is.** It is the shortest guide, it names each rule and its check, and it holds the one open gap (the Oban table, Part 2). Add that gap as one line.

### 3. Where an agent can misread the design

- **The to-do list is defined in four places**: `ui-and-operations.md:23` (an Item of the Progress page), `:25` (the `to_do` Query), `ubiquitous-language.md:145`, and `validation-and-review.md:28`. Three say different things about who gets what. The decision record is the source ([a Delay starts one alert](docs/decisions/20261204204344-a-delay-starts-one-alert.md), item 6). **Change:** one sentence, in UI and Operations: "The `to_do` Query gives the Owner the Delays and the TechLead the Waits."
- **The Stops data says what the Owner's list will show.** 122 Stops in 8 hours of Fri 2026-12-04 (`select count(*), min(began_at), max(began_at) from stops`). By Cause: `session-not-ended` 37 (22 still open, 308 minutes on average), `ci-running` 33 (4.4 minutes), `no-reason` 32 (10.1 minutes on average, 16 under one minute, 5 over ten), `ci-failed` 11 (0.1 minutes), `conductor-error` 9 (41.7 minutes on average, one of 137 minutes). No `owner-decision`, `merge-not-run` or `pull-request-unlinked` Stop was recorded, though the design names each. Two readings for the design: `session-not-ended` is the Cause that costs the most time, and the Stop Command of this afternoon should end it (it ran 15 times); and `conductor-error` is the second, with no guide text on what the Owner does with one. **Change:** the guide names the Cause list as the code has it, and says what each Cause asks of the Owner or the TechLead.

### 4. What each change costs, and which goal it can hurt

| Change | Cost | Goal it can hurt |
|---|---|---|
| Delete the Progress page and Controls sections | The design of the page is lost from the guide. The Card that builds it needs a design anyway, and the decision on Delays names the page as the upgrade of the labels. | Legibility for the future page, none today. |
| Delete section 5 and the graph | None. | None. |
| One sentence for the to-do list | None. | None. |

### 5. Where the design departs from the platform standard

- **Blue and Green on one host with one SQLite file and a `flock` Lock** (ADR 0028) departs from the Phoenix standard of a container deploy, with a reason: Conductor runs on the Owner's workstation with `tmux` sessions that outlive it. The reason holds. The latest record moved the build to `mix release` with `MIX_ENV=prod`, which is the Phoenix standard ([Deploying with Releases](https://hexdocs.pm/phoenix/releases.html)); the corrections index records the cost of the dev-mode departure before it.
- **Migrations before the smoke test, additive only** matches the standard expand-and-contract practice for zero-downtime deploys. The guide (`changing-code.md:44-49`) says it well.
- **A shell script that rotates the log** ([the server log rotates](docs/decisions/20261204153048-server-log-rotates.md)) departs from the corrections index rule "phoenix-not-shell: no new shell scripts, system services or file copies" (index, 2026-11-08). The record weighs `logrotate`, an Elixir process, `awk` and `rotatelogs`, and gives a reason for each. The Elixir process was rejected because "the server outlives the copy of Conductor". That is a consequence of the `setsid` start of ADR 0028 item 4; a standard release with `Logger` to a rotating file handler (Erlang's `logger_std_h` with `max_no_bytes` and `max_no_files`, [Erlang logger_std_h](https://www.erlang.org/doc/apps/kernel/logger_std_h.html)) needs no script and no second process. **Proposal:** when the Owner next touches the Deploy, replace `rotate-log.sh` with the logger handler.

---

## Part 10: Roadmap

`ROADMAP.md`, 52 lines; `ROADMAP-GRAPH.md`, 133 lines (drawn by Conductor).

### 1. The goals the design serves

- **Reproducibility.** The order comes from the dependencies in Gitea, and Conductor draws the graph (`ROADMAP.md:3-6`). Nobody keeps a list by hand.
- **Speed.** Layer 0 of the graph is the list of Cards that can go into Build now (`ROADMAP-GRAPH.md:7`).

### 2. Where a simpler design exists, and what it removes

- **Delete "The order rule" section** (`ROADMAP.md:15-17`). It is one sentence with no end: "Conductor serves the four goals". The link to `goals.md` can sit in the first paragraph.
- **Delete "The path" as a numbered chain** (`:19-35`). Line 10 says "Each step depends on the one before it", but the steps do not: RollBack, the Gitea twin, the label scope names and the EngineerState Sensor do not build on each other, and the graph holds the real dependencies. The section also keeps three numbering systems for one Card: "Card 8" (`:28`), "conductor#121" (`:28`) and the title. The shared rule names a Card "card <number>: <Title>" and never by a nickname. Keep one list, "Steps with no Card yet", with RollBack (`:21`), the label scope names (`:25`), the lane view (`:31`), the per-label check lists (`:33`), the Engineer Commands (`:43`), a message on a failed Deploy (`:50`), a newer master stops a Deploy (`:51`) and the boot start (`:52`). Each entry that has a Card already is in the graph and leaves this file.
- **Delete the "Not placed yet" entries that have a Card** (`:40-42, 45, 48`): cards 68, 70, 122 and 132 are nodes of the graph (`ROADMAP-GRAPH.md:21-22, 33, 38`). The entry for card 68 keeps one line of value, the Owner's deprioritization; that belongs on the Card.
- **The graph file is right as it is**, with one note: its title field is rendered with `#quot;` for a quote (`ROADMAP-GRAPH.md:45`), an escaping bug of `Conductor.Core.Roadmap`, not of the design.

### 3. Where an agent can misread the design

- **"A Card's pull request deletes its own step from this file"** (`ROADMAP.md:8`) makes every Card's pull request touch `ROADMAP.md`, so two open Cards conflict on it. The Stop comments of card 110 record this cost: "`ROADMAP.md`: each side deleted its own step, so neither line stays" ([comment 46374](https://git.dendral.net/dendral/conductor/issues/110#issuecomment-46374)). With the graph as the source, a Card that exists needs no step here. **Change:** only a step with no Card lives in this file, and the Card that is filed for it deletes the step.
- **The graph shows the review passes as a chain** (`ROADMAP-GRAPH.md:129`, "conductor#145 --> conductor#136 --> conductor#138 --> conductor#159 --> conductor#139 (5 Cards)"), which is right; and 31 Cards in Layer 0, which tells the Owner that most open Cards wait on nothing. That is the one number of the roadmap the Owner needs, and the file gives it in a list of titles. A count line at the top ("31 Cards can go into Build now") would save the Owner the count.

### 4. What each change costs, and which goal it can hurt

| Change | Cost | Goal it can hurt |
|---|---|---|
| Delete the path and the duplicated entries | None. The graph holds them. | None. |
| Only Cardless steps in `ROADMAP.md` | None. Fewer merge conflicts. | None. |
| A count line in the graph | One line in `Conductor.Core.Roadmap`. | None. |

### 5. Where the design departs from the platform standard

- **A roadmap drawn from issue dependencies and written to a branch** has no platform standard. The decision to keep it off master ([the roadmap graph on its own branch](docs/decisions/20261204200926-roadmap-graph-on-its-own-branch.md)) fixed a real cost (one merge made four CI runs). The reason holds.

---

## Part 11: The Decision Log

`docs/decisions/`, 51 records and a README.

### 1. The goals the design serves

- **Legibility and Reproducibility.** A session finds why the project is the way it is (dendral/guides `decision-log.md:8-9`). The records hold the Owner's words, which the guides do not (ADR 0024 Context is the best example).

### 2. Where a simpler design exists, and what it removes

- **One record is the current rule; the guide links it.** Today a rule's history is spread over "Status" lines that patch each other: ADR 0028's Status names 0009, 0038 and the server log record; 0038 replaces items of 0028; the prod release record replaces items of 0009, 0018 and 0038 ([Conductor runs as a prod release](docs/decisions/20261204221606-conductor-runs-as-a-prod-release.md), Decision). A reader who wants "how does Deploy work today" reads five records. The shared guide says "Follow the newest record" (`decision-log.md:26`) but gives no way to find the newest one for a topic. **Proposal:** each guide section names the one record that holds its current rule, and no record links forward to its replacement (the old record stays as written, as the shared guide requires). The guide is the index of the newest records.
- **Two records share the number 0020** (`0020-tell-engineer-on-red-ci.md`, `0020-tool-policy.md`), and the numbers jump from 0034 to 0037 (no 0035, 0036). The timestamp rule ([timestamp decision names](docs/decisions/20261204143036-timestamp-decision-names.md)) ends the problem for new records. The two 0020s stay a trap for a link "ADR 0020": the guides cite "ADR 0020" for the tool policy (`tool-policy.md:13`) and ADR 0033 cites "0020" for red CI. **Proposal:** rename one of the two to its timestamp form in one pull request, and fix the four links. The old-records rule ("keep their names") is the TechLead's, from the same record; the Owner can allow one exception.
- **Shorter records.** Seven records say "The Engineer made these choices. The Owner checks them at the pull request review" (0025, 0034, 0037, 0038, [the server log](docs/decisions/20261204153048-server-log-rotates.md), [the roadmap graph through the Git host](docs/decisions/20261204154954-roadmap-graph-through-the-git-host.md), [the Engineer ends with its work](docs/decisions/20261204162842-engineer-ends-with-its-work.md)). The shared guide writes a record for "a design decision: it picks one approach and rejects others" (`decision-log.md:16`). An Engineer's build choice with no alternative weighed (0025, 0037) is a moduledoc, not a record. The corrections index names the cost: "pushed the next decision before the current one was done ... named with files, card numbers and details" (2026-12-03). **Proposal:** a record needs an Owner's decision or a rejected alternative; otherwise the choice goes in the moduledoc.
- **Delete the "Departures From the Card" and "How the code differs from the card text" sections** (0002, 0028). They record a difference between a Card and its code at one date. The Card is closed, and the code is the truth. They are history with no reader.

### 3. Where an agent can misread the design

- **A record's "Decision" list and the guide's text differ in tense.** The record says "Card 4 adds the real actions" (0002), "conductor#109 moves the migration after the hand-over" (0028 item 11, now replaced). An agent reads an old record as a plan. The timestamp name helps; a one-line "Replaced by" at the top would help more, but the shared guide forbids an edit of an old record. **Change:** the guide's link is the signal. A guide never links a replaced record.
- **The records that record the Owner's words are the ones agents follow.** ADR 0024 ("We should remove rules"), 0026 ("Everything that stops a Card is a bug"), [timestamp decision names](docs/decisions/20261204143036-timestamp-decision-names.md) ("Just do it the way a log does it"). The corrections index has the same voice ("every rule names what it blocks", "smallest fix first", "design from the goal"). **Change:** each guide's "Purpose and Goals" section quotes the one Owner rule that the guide serves, in the Owner's words. One line each. An agent then measures a change against the rule, which is what how-we-work asks ("Know the Why First").

### 4. What each change costs, and which goal it can hurt

| Change | Cost | Goal it can hurt |
|---|---|---|
| Guides index the newest records | One pass over the guides' links. | None. |
| Rename one 0020 | Four link edits and one exception to a rule. | Reproducibility, a little: one old name changes. |
| Fewer, shorter records | Some build choices lose their written reason. The moduledoc holds it. | Legibility, if a moduledoc is skipped. |
| An Owner's rule in each guide's purpose | One line each; the Owner reviews the wording. | None. |

### 5. Where the design departs from the platform standard

- **ADR format with Context, Decision, Consequences** is the standard (Nygard). The timestamp name follows Ecto's migration names, which is the Phoenix standard for ordered files. Both reasons hold.
- **A record for every Card** departs from the standard "a record for an architecturally significant decision". The departure costs reading time and brings the 51 records in 7 days. The proposal above returns to the standard.

---

## Closing note

The three proposals that give the most for the least are the first three of the summary: mark what is unbuilt, remove the repeated `ReviewToDone` rows, and replace section 4's marker machinery with the two mechanisms that run. Each removes text, and none changes code. Pass 2 ([card 136: The Owner sees where agents fail to follow Conductor's design, and how the design can make it easier to follow](https://git.dendral.net/dendral/conductor/issues/136)) can measure the Stops and the corrections against the guides after the Owner decides on these.

