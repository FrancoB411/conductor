# Fresh scan: Conductor keeps one source of truth (milestone 12)

- Repo: /home/dendral-session/conductor/repo, branch master
- Commit scanned: `5cdb0c659bcb0610a93b93f3ceee5d7c734370dd` (git rev-parse HEAD, 2026-12-19)
- Method: read and grep only. No mix, no tests, no Gitea.

## Lenses used (exact text, for the re-run)

> The milestone goal (Owner, conductor milestone 12 "Conductor keeps one source of truth"): Franco trusts what Conductor shows. State lives only in, in order: (1) the Card on Gitea, read by the Sensors; (2) the job queue (Oban, unique by fingerprint); (3) memory, only when neither can hold it. Any other saved copy is a second source. One Actor, the StateKeeper, records all state (guides/architecture/loop-and-state.md:11-12; a restart rebuilds the same state). No code path does a job that another path does. The guides name only parts that exist. The code review checks every rule a diff can break.
>
> A. Second sources of state: every Ecto schema/table (priv/repo/migrations, lib/**/storage, lib/conductor/runtime/state_keeper/*_table.ex, *_recorder.ex), every ETS/persistent_term/Agent/GenServer state that a restart loses or that copies Gitea or Oban data. For each: what it holds, who writes/reads it, is it a copy of Gitea/Oban, does a restart rebuild it correctly.
> B. Two code paths for one job (two modules deciding the same thing; hand-written lists that duplicate a declaration — e.g. column lists, cause lists, fingerprint clauses).
> C. Timers/pollers that should be events (Poller children in lib/conductor/application.ex, config :pollers, Process.send_after, :timer).
> D. Guides that name parts that do not exist, or rules no test or review row keeps (guides/**/*.md vs lib/; "kept by" paths that do not exist).

Severity scale: wrong state shown / stall risk / drift risk / cosmetic.

## A. Second sources of state

| id | finding | evidence | severity |
|---|---|---|---|
| A1 | StateKeeper saves a copy of each open Card's Gitea Facts in `card_states` and loads it at start, before any Sensor read. | lib/conductor/runtime/storage/card_state.ex:3 "The saved Facts of one open Card, one row of the `card_states` table"; lib/conductor/runtime/state_keeper/card_table.ex:37 "Repo.all(CardState)" | wrong state shown |
| A2 | Guide endorses the `card_states` copy, against the milestone rule "any other saved copy is a second source". | guides/architecture/loop-and-state.md:114 "The StateKeeper saves open Facts for fast restarts." | drift risk |
| A3 | `card_states` keeps rows of Cards taken off the Board forever; no remover. | lib/conductor/runtime/storage/card_state.ex (Remover) "No remover deletes the row of a Card off the Board yet" | drift risk |
| A4 | StateKeeper stamps `merged_at`/`green_at` at the Clock Fact that first sees them, not Gitea's times; a downtime skews the merge budget. | lib/conductor/runtime/storage/merge_time.ex (moduledoc) "The StateKeeper writes each time at the Clock Fact that first sees it"; state_keeper/merge_table.ex:63 "DateTime.diff(merged_at, green_at)" | wrong state shown |
| A5 | StateKeeper stores Stops in SQLite, and ReportDelay also posts Delay comments on Gitea: two records of one Stop. | lib/conductor/runtime/storage/stop.ex:18 `schema "stops"`; state_keeper/stop_table.ex:39 "where: is_nil(stop.ended_at)" (open Stops loaded at start) | drift risk |
| A6 | StateKeeper keeps an Action log of each Command run, a copy of Oban job results, kept 30 days after Oban's rows go. | lib/conductor/runtime/storage/action.ex:21 `schema "actions"`; state_keeper.ex:114 "ObanUniqueJob writes one entry after each run of a Command" | drift risk |
| A7 | ToDoRecorder rebuilds the TechLead's read-list state from the Action log at restart: the log is used as a state store. | lib/conductor/runtime/state_keeper/to_do_recorder.ex:10 "that the TechLead read from the Action log (`Conductor.Core.ToDoReads.restore/2`)" | drift risk |
| A8 | StateKeeper saves each AI session's hook state in `session_states`; not on Gitea or Oban; restart reads it back as true. | lib/conductor/runtime/storage/session_state.ex:23 `schema "session_states"`; state_keeper/session_states.ex (moduledoc) "reads them back when the StateKeeper starts" | wrong state shown |
| A9 | CardMarks keeps "Engineer runs" marks in memory; restart loses them, so an Engineer that ended while down gives no EngineerEnded, Building label stays. | lib/conductor/runtime/state_keeper.ex:84 "After a restart no Card's Engineer is marked, so an Engineer that ended while Conductor was down publishes no Event." | wrong state shown |
| A10 | StateKeeper keeps Build order only from the newest BuildOrder Fact in memory; after restart the queue is unknown until a reconcile. | lib/conductor/runtime/state_keeper.ex:123 "Only the newest `BuildOrder` Fact sets it" | stall risk |
| A11 | StopRecorder counts failed Sensor reads and the last DeployFailed in memory only; restart clears the Owner's "unreachable" alert. | lib/conductor/runtime/state_keeper.ex:61 "keeps the newest `DeployFailed` Fact ... in memory only"; :64 "counts the failed reads in a row of each pull Sensor, in memory only" | wrong state shown |
| A12 | StateKeeper saves Owner Settings plus derived `limit_moved_in`/`limit_change` rows; derived rows copy a computation from merge data. | lib/conductor/runtime/storage/setting.ex (moduledoc) "two more rows keep the week in which the Engineer limit last followed the change failure rate" | drift risk |
| A13 | StateKeeper saves measures computed from `merge_times` and `stops`: a copy of a copy, never recomputed. | lib/conductor/runtime/state_keeper/measure_table.ex:45 "Repo.insert_all(Measure, rows, on_conflict: :nothing" | drift risk |
| A14 | StateKeeper saves review Scores in `review_scores`; the review comment on Gitea is the source. | lib/conductor/runtime/storage/review_score.ex:22 `schema "review_scores"` ("the GitHost Sensor's read of the same review on each Poller pass records it once") | drift risk |
| A15 | Grants, grant uses, session ends: only Conductor holds them (no Gitea/Oban home); justified third store, but not named in the milestone order. | lib/conductor/runtime/state_keeper/grants.ex:24 "Repo.insert(struct(Grant"; storage/session_end.ex:19 `schema "session_ends"` | cosmetic |
| A16 | Check results and RunAgain requests live in memory only; restart reruns all Checks (correct by design). | lib/conductor/runtime/state_keeper.ex:18 "keeps the saved result of each Check of a Card in memory" | cosmetic |
| A17 | `Conductor.Turns` ETS holds between-turns flags from SessionStates; rebuilt from `session_states` (see A8). | lib/conductor/turns.ex:29 ":ets.new(__MODULE__, [:named_table, :protected" | cosmetic |

## B. Two code paths for one job

| id | finding | evidence | severity |
|---|---|---|---|
| B1 | Six modules hand-write the "live columns" list instead of reading one declaration. | inputs/sensors/board.ex:18 `@columns ["Build", "Review"]`; inputs/api/authenticator/account.ex:21 `@live ["Build", "Review"]`; state_keeper/progress_view.ex:28 `@lane_columns ["Build", "Review"]`; inputs/api/command_route.ex:181 `in ["Build", "Review"]`; state_keeper/stop_view.ex:316,369 `when column in ["Build", "Review"]` | drift risk |
| B2 | DependencyReader, Approval and Reasons write their own column lists beside CommandPicker's `@columns`. | inputs/sensors/git_host/dependency_reader.ex:42 `@board_columns ["Draft", "Build", "Review"]`; core/approval.ex:32 `@not_moved [nil, "Draft"]`; core/reasons.ex:179 `[{"Draft", "Build"}, {"Build", "Review"}]`; core/command_picker.ex:98 `@columns [` | drift risk |
| B3 | Stops holds the Cause list four times: `@causes`, `@words`, `@pills`, config budgets; a test copies it a fifth time. | core/stops.ex:126 `@causes ~w(owner-decision ...)`; :147 `@words %{`; :172 `@pills [`; config/config.exs:124 `budgets: %{`; test/laws/stops_laws_test.exs:57 `@causes ~w(` | drift risk |
| B4 | Config budgets omit `pull-request-unlinked`, so that Stop never becomes a Delay and never alerts the Owner. | core/stops.ex:384 "case @budgets[cause] do"; config/config.exs:125-141 (no "pull-request-unlinked" key) | stall risk |
| B5 | `not-acknowledged` sits in `@words` and `@pills` but not in `@causes`: the lists already differ. | core/stops.ex:163 `"not-acknowledged" => "not seen by the TechLead"` vs :126 `@causes` | drift risk |
| B6 | CommandPicker hand-builds about 30 fingerprint strings in place; some are bare heads with no Card or Command prefix. | core/command_picker.ex:143 `fingerprint: head, head: head`; :431 `fingerprint: head`; :490 `fingerprint: commit`; :197 `card <> ":moved-back:"` | drift risk |
| B7 | CommandResults writes a Column Fact for a done move, and the Board Sensor writes the same Fact: two writers of one Fact. | core/command_results.ex:52 `[%Column{card: card, column: "Draft"}]`; inputs/sensors/board.ex:84 `StateKeeper.update(%Column{card: card, column: "Draft"})` | drift risk |
| B8 | Gitea Adapter retries a 5xx with its own sleep loop, beside Oban's retries and `Poller.wait_until/2`. | adapters/git_host/gitea.ex:1153 ":timer.sleep(setting(:update_retry_ms) || @update_retry_ms)" | drift risk |
| B9 | The webhook and the 10 s reconcile both read Cards into the StateKeeper; only the reconcile gives BuildOrder. | inputs/api/gitea_webhook.ex (moduledoc) "The 10 s reconcile of the Poller stays as the backstop."; state_keeper.ex:123 "a Card that a webhook reads into Build waits for the next board reconcile" | stall risk |
| B10 | Stage-to-column mapping lives in CommandPicker `@columns` and again in Stops `@pills` (`{:draft, "Draft"...}`). | core/command_picker.ex:99 `{:draft, "Draft", 0}`; core/stops.ex:192 `{:draft, "Draft", :not_running}` | cosmetic |

## C. Timers and pollers that should be events

| id | finding | evidence | severity |
|---|---|---|---|
| C1 | Board Poller reconciles every 10 s although the Gitea webhook gives each change. | config/config.exs:53 "every: 10_000"; inputs/poller_pass.ex (moduledoc) "`:board`: the board reconcile ... every `every` (10 s)" | drift risk |
| C2 | Engineers Poller reads tmux every 10 s although SessionStart/SessionEnd hooks give starts and ends. | inputs/poller_pass.ex (moduledoc) "`:engineers`: the state line of each Engineer ... every `every`" | stall risk |
| C3 | GitHost dependency Poller reads every 10 s; dependencies change only on a Card edit (a webhook event). | inputs/poller_pass.ex (moduledoc) "`:git_host`: the dependencies of the open Cards ... every `every`" | drift risk |
| C4 | Measures Poller runs every 10 min for a due-once period: a "Due time" that the guide places on the Clock Fact. | config/config.exs:56 "measures_every: 600_000"; guides/architecture/loop-and-state.md:157 "Due time ... The StateKeeper's pass on each `Clock` Fact handles it" | drift risk |
| C5 | Clock Poller drives all Stop writes each second (by design, a Sensor). Writes must end within 1 s. | config/config.exs:54 "clock_every: 1_000"; state_keeper.ex:57 "the writes of one Clock Fact must end within 1 second" | stall risk |
| C6 | Gitea Adapter sleeps inside a Command for retries (see B8). | adapters/git_host/gitea.ex:1153 ":timer.sleep(" | drift risk |
| C7 | LoginWatch debounce with `Process.send_after` (500 ms settle); a kept timer with a scan entry. | runtime/login_watch.ex:72 "Process.send_after(self(), :copy, state.settle)" | cosmetic |

## D. Guides vs code, and rules with no keeper

| id | finding | evidence | severity |
|---|---|---|---|
| D1 | No guide rule says "state lives only in Gitea, Oban, then memory", so no review row checks it. | grep "source of truth\|second source" in guides/: no hit; checklist rows come only from "(checked by review:" lines, core/code_review/checklist.ex:5 | drift risk |
| D2 | Guide says the StateKeeper "never stores a separate copy", yet card_states, merge_times, measures, stops are copies. | guides/architecture/loop-and-state.md:110 "It never stores a separate copy of a Card's Stage" | wrong state shown |
| D3 | "One Actor records all state" names approval tests as its keepers; they test approval, not single ownership or restart rebuild. | guides/architecture/loop-and-state.md:12 "(kept by `test/conductor/core/approval_test.exs` and ...moved_into_build_test.exs)"; approval_test.exs:74 "the move into Build records the Card as it stands" | drift risk |
| D4 | "A restart rebuilds the same state" has no kept-by, though test/conductor/runtime/state_keeper_restart_test.exs exists. | guides/architecture/loop-and-state.md:13 "**Reproducibility.** ... so a restart rebuilds the same state." | drift risk |
| D5 | No guide rule or review row for "one code path per job" or "no hand-written copy of a declared list". | guides/architecture/loop-and-state.md:11 "Every Actor has one clear job on one path." (no kept-by, no checked-by-review) | drift risk |
| D6 | modules.md names `config/rules.ex` and `core/lifecycle/stages/`; neither exists. | guides/architecture/modules.md:55 "**Rules (`config/rules.ex`):** Loads the Stage ... (`core/lifecycle/stages/`" | cosmetic |
| D7 | Two decision records share number 0020. | docs/decisions/0020-tell-engineer-on-red-ci.md, docs/decisions/0020-tool-policy.md | cosmetic |
| D8 | Checked: every "kept by" test path in guides/ exists; every `Conductor.*` and `StateKeeper.*` module that guides/ names exists. | script over guides/**/*.md vs lib/, test/ (no misses) | (none) |
