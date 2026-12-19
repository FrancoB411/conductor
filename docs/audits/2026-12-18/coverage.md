# Coverage of the claims of 2026-12-18

The TechLead checked 116 live claims against the open and done Cards on Sat 2026-12-19. The claims are the 93 claims of [claims.md](claims.md) and 23 new claims from [fresh-scan.md](fresh-scan.md).

## Summary

| Verdict | Count | Meaning |
| :--- | ---: | :--- |
| COVERED | 41 | The plan of an open Card ends the claim, as written. |
| DONE | 27 | A closed Card ended the claim, and the code at master proves it. |
| PARTLY | 10 | An open Card's plan ends a part of the claim; the note names the missing part. |
| NOT COVERED | 38 | No Card ends the claim. |
| DONE-BUT-STILL-PRESENT | 0 | No closed Card left its claim in the code at master. |

- The audit reads conductor master `5cdb0c65`, Dendral-Platform master, and the open Cards of conductor milestone 12, guides milestone 21 and Dendral-Platform milestone 10.
- Paths are relative to the repo that the group names: conductor, except group P (Dendral-Platform).
- The section "Proposed Cards" groups the 48 open claims into 8 new Cards and 9 additions to open Cards.
- The section "Conflicts" names 4 conflicts and 1 overlap in conductor, and 2 conflicts in Dendral-Platform.

## How the fresh-scan findings merge

The fresh scan found 41 findings. 17 repeat a claim, 23 give new claims, and 1 (D8) found nothing.

| Fresh finding | Result |
| :--- | :--- |
| A1, A2, A3 | Repeat S3 and S4: card conductor#545 step 1 and step 4, and card conductor#546 drop the copy and the guide line `:114`. |
| A4 | Repeats S10. |
| A5 | New S18. |
| A6 | New S19. |
| A7 | Repeats S12; the Owner chose the Action log as the home of the read (N16). |
| A8 | New S20. |
| A9 | Repeats S14. |
| A10 | Repeats S13. |
| A11 | Repeats N5; card conductor#534 Out of Scope says Deploy sends `DeployFailed` again at each pass. |
| A12 | New S21. |
| A13 | Repeats D3. |
| A14 | New S22. |
| A15 | New S23. |
| A16 | Repeats S17 (the run-again requests); Check results in memory are right by design. |
| A17 | Repeats N4. |
| B1 | New C9. |
| B2 | New C10; the Approval part repeats C5, which the Owner decided (N11). |
| B3, B5 | New T17. |
| B4 | New T18. |
| B6 | New C11. |
| B7 | New C12. |
| B8, C6 | New E9. |
| B9 | New E10. |
| B10 | New C13. |
| C1, C2, C3 | New E11. |
| C4 | New D7. |
| C5, C7 | Not needed: the Clock Sensor and the LoginWatch settle timer are by design. |
| D1 | New G19. |
| D2 | New G20. |
| D3 | New G21. |
| D4 | New G22. |
| D5 | New G23. |
| D6 | Repeats G10. |
| D7 | New G24. |
| D8 | No claim: every "kept by" path exists. |

## S. StateKeeper's own records

| ID | Claim | Verdict | Card | Note |
| :--- | :--- | :--- | :--- | :--- |
| S1 | StopRecorder keeps done, acted and first-Clock-Fact records in memory. | COVERED | [conductor#545](https://git.dendral.net/dendral/conductor/issues/545) | Step 2: "delete `done`, `acted` and `known_from`". |
| S2 | conductor#516 patched S1 with `known_from` floors. | COVERED | conductor#545 | Step 3: "delete the floor of Conductor's start". |
| S3 | A restart reloads `card_states`, so Rule 9 sends a false "merge not run". | COVERED | conductor#545 | Step 1: "`init/1` (`:386`) starts with no Cards". |
| S4 | The saved `card_states` copy leaves out four kinds of data and patches three back. | COVERED | conductor#545, [conductor#546](https://git.dendral.net/dendral/conductor/issues/546) | conductor#546: "a new migration ... that drops `card_states`". |
| S5 | The done merge job already holds what `done.merged` holds. | COVERED | conductor#545 | Step 2: StopTable gives "each Card's completed `merge_pull_request` head". |
| S6 | An empty start ends every running Engineer. | DONE | [conductor#541](https://git.dendral.net/dendral/conductor/issues/541) | `lib/conductor/runtime/state_keeper/card_marks.ex:10-12`: a Card that the StateKeeper does not hold "gets none". |
| S7 | An empty start ends each open Stop and reopens it. | DONE | [conductor#542](https://git.dendral.net/dendral/conductor/issues/542) | `lib/conductor/core/stops/known.ex:56`: `cause(_cause, %{over: :not_open})` gives `:unknown`. |
| S8 | The approved inputs live only in `card_states`. | COVERED | [conductor#543](https://git.dendral.net/dendral/conductor/issues/543) | Step 1: "A new change of input `:approved` writes the approval marker". |
| S9 | The failed-commit list grows one Fact at a time. | COVERED | [conductor#544](https://git.dendral.net/dendral/conductor/issues/544) | Step 3: "`record/2` builds the list from the Fact's `failed` alone". |
| S10 | MergeTable records times from Conductor's clock. | COVERED | [conductor#537](https://git.dendral.net/dendral/conductor/issues/537) | Step 2: "Delete the `now` argument of `update/2`". |
| S11 | PerformanceRecorder can mark the newest merge as failed after a restart. | COVERED | conductor#537 | Step 3: "delete the `kept` comparison". |
| S12 | ToDoReads saves one fingerprint of the whole list. | COVERED | [conductor#534](https://git.dendral.net/dendral/conductor/issues/534) | Step 2: "put the keys into `seen`". |
| S13 | The StateKeeper edits a memory copy of the Build order at each Column Fact. | DONE | [conductor#525](https://git.dendral.net/dendral/conductor/issues/525) | `lib/conductor/runtime/state_keeper.ex:122-124`: "Only the newest `BuildOrder` Fact sets it". The first reconcile refills it. |
| S14 | CardMarks marks the Building label from memory. | COVERED | [conductor#538](https://git.dendral.net/dendral/conductor/issues/538) | Plan: "`of/4` gives one Event ... with no running Engineer and no Command in flight". |
| S15 | An empty start loses Draft Cards' blocked and spec-invalid Stops. | NOT COVERED | none | conductor#545 Out of Scope names a new Card that nobody filed. |
| S16 | The daily clean on the first Clock Fact can delete an open Card's log. | COVERED | conductor#545 | Step 2: "the clean (`:327`) waits for the first `BuildOrder` Fact". |
| S17 | A restart loses each request to run a Check again. | NOT COVERED | none | conductor#545 Out of Scope names a new Card that nobody filed. |
| S18 | The StateKeeper keeps each Stop in the `stops` table, and ReportDelay posts it on Gitea too. | NOT COVERED | none | `lib/conductor/runtime/storage/stop.ex:18`. No decision says which record is the source. |
| S19 | The StateKeeper keeps an Action log that copies Oban job results for 30 days. | NOT COVERED | none | `lib/conductor/runtime/state_keeper.ex:114`. No decision names the log as a third store. |
| S20 | The StateKeeper saves each session's hook state in `session_states` and reads it back as true. | NOT COVERED | none | `lib/conductor/runtime/storage/session_state.ex:23`. A restart trusts a hook state that can be old. |
| S21 | The StateKeeper saves the derived rows `limit_moved_in` and `limit_change` beside the Owner's Settings. | NOT COVERED | none | `lib/conductor/runtime/storage/setting.ex` moduledoc. The Measures Card should compute them. |
| S22 | The StateKeeper saves review Scores in `review_scores`, a copy of the review comment. | NOT COVERED | none | `lib/conductor/runtime/storage/review_score.ex:22`. |
| S23 | Only Conductor holds grants, grant uses and session ends, and no rule names this third store. | NOT COVERED | none | `lib/conductor/runtime/state_keeper/grants.ex:24`; `storage/session_end.ex:19`. |

## T. Stops and the to-do list

| ID | Claim | Verdict | Card | Note |
| :--- | :--- | :--- | :--- | :--- |
| T1 | The Stop Rules work out the wait reason again from raw Facts. | COVERED | [conductor#531](https://git.dendral.net/dendral/conductor/issues/531) | Step 1: "add `waits_on/2`, the Cause of the Check that stops the walk". |
| T2 | A Card that stops at NoConflicts or MasterCurrent gets no Stop. | COVERED | conductor#531 | Success Criteria law: "whose walk stops at a Check ... then the Card has an open Stop". |
| T3 | Conductor says "No CI started" for a job that waits on other jobs. | COVERED | [conductor#527](https://git.dendral.net/dendral/conductor/issues/527) | Step 1: "give nil while `ci == \"pending\"`". |
| T4 | StopRecorder times two waits from timers that a restart resets. | COVERED | [conductor#533](https://git.dendral.net/dendral/conductor/issues/533) | Step 2: "`over` is `pushed_at` plus 'No CI started after'". |
| T5 | Two rules time one start wait. | COVERED | conductor#533 | Step 3: "one start Rule, from that time". |
| T6 | Two timers say "Conductor is late". | COVERED | [conductor#536](https://git.dendral.net/dendral/conductor/issues/536) | Plan: "`in_flight/2` ... and the budget of `next/3` ... call one function". |
| T7 | Stops and EngineerState each hold a list of hook states. | COVERED | conductor#536 | Plan: "delete `@working` and `@asking`". |
| T8 | Two readers decide that a Command is done. | COVERED | conductor#536 | Plan: "give `done?/1`, the one reader of a done result". |
| T9 | The Stops say "waiting on the Owner" before the GitHost Sensor reads the new pull request. | DONE | conductor#542 | `lib/conductor/core/stops.ex:640`: `unread_pull("owner-decision", %{pull: :unknown})` gives `:unknown`. |
| T10 | Each CI bot comment or prompt into an idle Engineer ends the ci-running Stop and starts it again. | NOT COVERED | none | `lib/conductor/core/stops.ex:600-601`: a hook in `@working` gives `{nil, at}`. |
| T11 | A notify or tell_engineer Command in flight ends the CI wait. | NOT COVERED | none | `lib/conductor/core/stops.ex:541-546` gives `in_flight/2`; `lib/conductor/commands/tell_engineer.ex:19` says `moves_card: true`. |
| T12 | A later permission_prompt notice gives one dialog two Stop rows. | NOT COVERED | none | No Card names it. |
| T13 | StopRecorder records the wrong ender, while `Known.ender` knows the true one. | NOT COVERED | none | `lib/conductor/core/stops.ex:809-826`: `ended_by/3` never calls `Known.ender/2`; it falls to "card-changed". |
| T14 | An owner-decision Stop of Dendral-Platform never reached the TechLead's to-do list. | PARTLY | conductor#534 | conductor#534 fixes the read state after a restart. No scenario proves that a Stop of another repo reaches the list. |
| T15 | A ci-failed Delay reached the Owner, but not the TechLead's to-do list. | PARTLY | conductor#534 | As T14: the root cause is not proven, and no scenario names it. |
| T16 | A restart gives a false ci-failed Stop while the Engineer works. | PARTLY | conductor#541, conductor#542 (Done) | No law or scenario proves it gone. conductor#545 Story can add the case. |
| T17 | Stops holds the Cause list four times, and a test copies it a fifth time; two lists already differ. | NOT COVERED | none | `lib/conductor/core/stops.ex:126`, `:147`, `:172`; `config/config.exs:124`; `test/laws/stops_laws_test.exs:57`. `not-acknowledged` sits in `:163` but not in `:126`. conductor#536 drops only `no-reason`. |
| T18 | The budget map has no `pull-request-unlinked` key, so that Stop never becomes a Delay. | NOT COVERED | none | `lib/conductor/core/stops.ex:384` reads `@budgets[cause]`; `config/config.exs:122-145` has no such key. Stall risk. |

## C. CommandPicker, Commands and the job queue

| ID | Claim | Verdict | Card | Note |
| :--- | :--- | :--- | :--- | :--- |
| C1 | The update_branch fingerprint holds only the head commit. | COVERED | [conductor#574](https://git.dendral.net/dendral/conductor/issues/574) | Step 2: "`update_branch.ex`: add `master`". |
| C2 | Commands read Gitea again for Card text, Epic and failed checks. | COVERED | [conductor#526](https://git.dendral.net/dendral/conductor/issues/526) | Step 4: Commands "read the params and call no `GitHost.card/1`". |
| C3 | StopTable holds its own list of the Commands that move a Card. | DONE | conductor#525 | `lib/conductor/runtime/state_keeper/stop_table.ex:33` reads `CommandModules.moves_card()`. |
| C4 | Events holds its own copy of the column order. | DONE | conductor#525 | `lib/conductor/core/events.ex:105` calls `CommandPicker.later?/2`. |
| C5 | Approval holds its own list of moved columns. | DONE | [conductor#560](https://git.dendral.net/dendral/conductor/issues/560) | `lib/conductor/core/approval.ex:30-32` is the one rule that the Owner decided (N11). |
| C6 | After each merge, MasterCurrent updates every green branch behind master. | DONE | [conductor#548](https://git.dendral.net/dendral/conductor/issues/548) | `lib/conductor/core/command_picker.ex:140-146` updates only the head of each repo's order. |
| C7 | A restart leaves a running Oban job stuck. | NOT COVERED | none | No Card names it. |
| C8 | The merge queue's `admit/1` has no Lynx test, and a Card that waits on the Owner holds its turn. | DONE | conductor#548 | `test/laws/support/command_picker_laws.ex:74-95` proves `admit/1`; `lib/conductor/core/events/build_queue.ex:107-108`: a Card "waits on no person". |
| C9 | Six modules hand-write the live columns `["Build", "Review"]`. | NOT COVERED | none | `lib/conductor/inputs/sensors/board.ex:18`; `inputs/api/authenticator/account.ex:21`; `state_keeper/progress_view.ex:28`; `inputs/api/command_route.ex:181`; `state_keeper/stop_view.ex:316`. |
| C10 | DependencyReader and Reasons write their own column lists beside the CommandPicker. | NOT COVERED | none | `lib/conductor/inputs/sensors/git_host/dependency_reader.ex:42`; `lib/conductor/core/reasons.ex:179`. |
| C11 | The CommandPicker hand-builds about 30 fingerprint strings. | PARTLY | conductor#574 | conductor#574 keys only the fix Commands. Starts, moves and reports keep hand keys, such as `command_picker.ex:154`. |
| C12 | CommandResults and the Board Sensor both write the Column Fact. | NOT COVERED | none | `lib/conductor/core/command_results.ex:52`; `lib/conductor/inputs/sensors/board.ex:84`. |
| C13 | Stops `@pills` maps Stages to columns a second time. | NOT COVERED | none | `lib/conductor/core/command_picker.ex:99`; `lib/conductor/core/stops.ex:192`. |

## E. Sensors, Engineers and sessions

| ID | Claim | Verdict | Card | Note |
| :--- | :--- | :--- | :--- | :--- |
| E1 | EngineerState records an unmarked prompt as the Owner's. | DONE | [conductor#524](https://git.dendral.net/dendral/conductor/issues/524) | `lib/conductor/core/engineer_state.ex:99-110`: a tool-typed prompt gives "engineer". |
| E2 | Three rules name who sent a prompt. | DONE | conductor#524 | `lib/conductor/core/engineer_state.ex:99` holds the one rule; the Sensor calls it. |
| E3 | HookRoute relays Conductor's to-do text with the Owner's scope. | DONE | conductor#524 | The `from=conductor` marker gives "conductor" at `lib/conductor/core/engineer_state.ex:103`. |
| E6 | The session-start hook reads Gitea. | NOT COVERED | none | `lib/conductor/inputs/session_start.ex:107` calls `GitHost.file/3` for the guide. |
| E7 | A logged-out Engineer sat 6 h with no Stop. | DONE | [conductor#564](https://git.dendral.net/dendral/conductor/issues/564) | `config/config.exs:141` gives `logged-out` a budget; `lib/conductor/core/stops/known.ex:114` names its ender. |
| E8 | The Dendral-Platform#908 Engineer went silent, likely logged out. | DONE | conductor#564 | As E7. |
| E9 | The Gitea Adapter retries a 5xx in its own sleep loop, beside Oban's retries. | NOT COVERED | none | `lib/conductor/adapters/git_host/gitea.ex:1153`: `:timer.sleep(...)`. |
| E10 | The webhook reads Cards, but only the 10 s reconcile gives the Build order. | NOT COVERED | none | `lib/conductor/runtime/state_keeper.ex:123-124`: a webhook Card "waits for the next board reconcile". |
| E11 | The Board, Engineers and dependency Pollers read every 10 s, while hooks and webhooks give each change. | NOT COVERED | none | `config/config.exs:53`; `lib/conductor/inputs/poller_pass.ex` moduledoc. |

## I. CI workflows and the CI runner

| ID | Claim | Verdict | Card | Note |
| :--- | :--- | :--- | :--- | :--- |
| I1 | CI takes a median 9 min per conductor run. | DONE | conductor#548, [conductor#555](https://git.dendral.net/dendral/conductor/issues/555) | No Card measures the CI time again. |
| I2 | A re-run of an old commit cancels the newest commit's run. | DONE | conductor#555 | `.gitea/workflows/pr-qa.yml:12-16`: a re-run adds its own head commit to the group. |
| I3 | Code Scan runs on a docs-only push. | DONE | conductor#555 | `.gitea/workflows/code-scan.yml:47-57` skips a text-only change. |
| I4 | Setup takes 26-30% of a CI run. | NOT COVERED | none | Serves no clause. |
| I5 | Code review runs again after each pure master update. | NOT COVERED | none | `lib/conductor/core/lifecycle/checks/code_review_passed.ex:26-30` passes only on the reviewed head. |
| I6 | A run whose needs-job never starts stays queued forever. | NOT COVERED | none | Serves no clause. |
| I7 | wait-ci.sh reports a false success. | NOT COVERED | none | Serves no clause. |

## D. Displays and measures

| ID | Claim | Verdict | Card | Note |
| :--- | :--- | :--- | :--- | :--- |
| D1 | The Controls page calls the StateKeeper and PubSub directly. | DONE | [conductor#535](https://git.dendral.net/dendral/conductor/issues/535) | `lib/conductor_web/` holds no call to `StateKeeper.`; `controls_live.ex:15` and `:61` name it in text only. |
| D2 | boundary.md:55 claims a build check that does not exist. | COVERED | [conductor#561](https://git.dendral.net/dendral/conductor/issues/561) | Step 1: "fails on each alias, call or module reference of `Conductor.Runtime.StateKeeper`". |
| D3 | Measures saves only closed periods. | NOT COVERED | none | Card conductor#569 names the unfiled Measures Card "conductor#\<B\>". It waits on the Owner's goals (N23). |
| D4 | `change_failure_rate` matches only "Revert" or "Fix" titles. | NOT COVERED | none | `lib/conductor/core/measures.ex:25`. |
| D5 | `time_to_restore` counts every Stop. | NOT COVERED | none | `lib/conductor/core/measures.ex:14`. |
| D6 | `owner_moves` and merges are always 0. | NOT COVERED | none | `lib/conductor/core/measures.ex:18-19`. |
| D7 | A Poller runs Measures every 10 min for a period due once. | NOT COVERED | none | `config/config.exs:56`; `guides/architecture/loop-and-state.md:157` gives the due time to the Clock Fact. |

## X. Dead code and data

| ID | Claim | Verdict | Card | Note |
| :--- | :--- | :--- | :--- | :--- |
| X1 | Stops write `engineer` and `last_hook`, and nothing reads them. | DONE | [conductor#528](https://git.dendral.net/dendral/conductor/issues/528), [conductor#530](https://git.dendral.net/dendral/conductor/issues/530) | `priv/repo/migrations/20261219030658_drop_unread_columns_and_refusals.exs`; `lib/conductor/runtime/storage/stop.ex` holds neither field. |
| X2 | The `refusals` table and `prompted_at` wait for a Contract Card. | DONE | conductor#530 | The same migration drops both; `lib/` names neither. |
| X3 | Two one-time Mix tasks and BranchCleanup stay in the code. | DONE | conductor#528 | `lib/mix/tasks/` holds four tasks, none of them; `lib/conductor/branch_cleanup.ex` is gone. |
| X4 | The Cause `no-reason` stays in the list of Causes. | COVERED | conductor#536, conductor#531 | conductor#536: "delete `no-reason` from `@causes`". `lib/conductor/core/stops.ex:126` still holds it. |
| X5 | Grants writes `grant_uses`, and nothing reads it. | NOT COVERED | none | `lib/conductor/runtime/state_keeper/grants.ex:37` is the only writer, and no module reads it. |

## G. Guides and code review

| ID | Claim | Verdict | Card | Note |
| :--- | :--- | :--- | :--- | :--- |
| G1 | No review mark checks the reproducibility principle. | COVERED | [conductor#529](https://git.dendral.net/dendral/conductor/issues/529) | Plan: mark `loop-and-state.md#1-purpose-and-goals`. |
| G2 | Card conductor#491 rewrote the guide to fit its plan. | COVERED | conductor#545 | Step 4: "delete the memory exception of `:112` and the saved copy of `:114`". |
| G3 | SpecValid lets a Card through with no Audit and no Reuse line. | DONE | [conductor#500](https://git.dendral.net/dendral/conductor/issues/500) | `lib/conductor/core/card_spec.ex:16-17` and `:35` require both. |
| G4 | The card-writing guide claims a full template check. | COVERED | [guides#24](https://git.dendral.net/dendral/guides/issues/24) | Plan: "each repo's guide lists the sections that its validator requires". |
| G5 | 43 sections carry no review mark. | COVERED | conductor#529, [guides#26](https://git.dendral.net/dendral/guides/issues/26) | 17 and 14 sections get a mark. |
| G6 | Four marked sections name a build check. | COVERED | conductor#529 | Plan: "Change four marks". |
| G7 | Two communication-guide sections are vague. | DONE | [guides#21](https://git.dendral.net/dendral/guides/issues/21) | The guide now limits sentences to 20 and 25 words and puts the answer first. |
| G8 | how-we-work#1 mixes rules with process steps. | COVERED | [guides#22](https://git.dendral.net/dendral/guides/issues/22) | Plan: "Move the process steps ... into a new section". |
| G9 | modules.md's purpose section runs into the list of parts. | DONE | [conductor#521](https://git.dendral.net/dendral/conductor/issues/521) | `guides/architecture/modules.md:3` and `:21` split the two sections. |
| G10 | Conductor's guides name parts that do not exist. | COVERED | [conductor#522](https://git.dendral.net/dendral/conductor/issues/522) | Plan: "give the real Sensors, the one Config module, the real lifecycle folders". |
| G11 | The Engineer-end texts disagree with the code. | COVERED | conductor#522 | Plan: "say that every end deletes the user". |
| G12 | The shared guides name records NNNN and "Closes org/repo#n". | COVERED | [guides#23](https://git.dendral.net/dendral/guides/issues/23) | Plan: both rule edits. |
| G13 | how-we-work#6 names a message protocol that does not exist. | COVERED | [guides#25](https://git.dendral.net/dendral/guides/issues/25) | Plan: "replace the term table, the four-message table and the `message_owner` rule". |
| G14 | testing.md says every test names ZOMBIES labels. | COVERED | guides#26 | Plan: line 70 gets the approved new text. |
| G15 | ui-and-operations#5 promises three Credo checks. | COVERED | [conductor#532](https://git.dendral.net/dendral/conductor/issues/532) | Plan: two policy tests, and the guide names the boundary compiler. |
| G16 | ui-and-operations#5 promises an Event publisher test. | NOT COVERED | none | conductor#532 Out of Scope says "its own Card", and nobody filed it. |
| G17 | The guides hold 172 links at 127.0.0.1:3000. | DONE | [conductor#557](https://git.dendral.net/dendral/conductor/issues/557) | Only `guides/architecture/changing-code.md:82` names the address, as a forbidden form. |
| G18 | The TechLead's replies break the communication guide. | COVERED | [conductor#540](https://git.dendral.net/dendral/conductor/issues/540) | Plan: "one rule `sentence-length` in `reply_rules/2`". conductor#539 is done. |
| G19 | No guide rule states the order of sources, so no review row checks it. | PARTLY | conductor#545 | Step 4 writes the order into the guide. No Card adds a review mark to that rule. |
| G20 | The guide says the StateKeeper "never stores a separate copy", yet four tables are copies. | PARTLY | conductor#545 | Step 4 changes `:112` and `:114`, not `guides/architecture/loop-and-state.md:110`. |
| G21 | "One Actor records all state" names two approval tests as its keepers. | NOT COVERED | none | `guides/architecture/loop-and-state.md:12`. Those tests prove the approval, not single ownership. |
| G22 | The reproducibility principle has no "kept by". | NOT COVERED | none | `guides/architecture/loop-and-state.md:13`; `test/conductor/runtime/state_keeper_restart_test.exs` exists. |
| G23 | No mark or review row keeps "one code path per job". | NOT COVERED | none | `guides/architecture/loop-and-state.md:11`. conductor#529 gives section 1 another reason. |
| G24 | Two decision records share the number 0020. | NOT COVERED | none | `docs/decisions/0020-tell-engineer-on-red-ci.md`; `docs/decisions/0020-tool-policy.md`. |

## P. Dendral-Platform infrastructure

| ID | Claim | Verdict | Card | Note |
| :--- | :--- | :--- | :--- | :--- |
| P1 | Verify scripts run in a module folder that Terragrunt never set up. | DONE | [Dendral-Platform#932](https://git.dendral.net/dendral/Dendral-Platform/issues/932) | `scripts/dendral-infra.sh:174-175` runs `tofu init` before the verify at `:211`. |
| P2 | The build copy lacks scripts/. | DONE | Dendral-Platform#932 | `scripts/dendral-infra.sh:165-166` copies the whole repo. |
| P3 | check-backup and drift checks print FAIL lines after a good apply. | PARTLY | Dendral-Platform#932 | One cause is gone. Nobody posted the Owner's smoke run with `verify=pass`. |
| P4 | restore-test covers only vaultwarden and conductor. | PARTLY | [Dendral-Platform#934](https://git.dendral.net/dendral/Dendral-Platform/issues/934), [#937](https://git.dendral.net/dendral/Dendral-Platform/issues/937) | `dendral/cmd/backup.go:13` is unchanged. Dendral-Platform#934 adds coolify. The other restores wait on [Dendral-Platform#908](https://git.dendral.net/dendral/Dendral-Platform/issues/908). |
| P5 | The storage UUID sits in seven tfvars files and is hand-made. | COVERED | [Dendral-Platform#933](https://git.dendral.net/dendral/Dendral-Platform/issues/933), [#939](https://git.dendral.net/dendral/Dendral-Platform/issues/939) | `terraform/root.hcl:34` holds the one copy. Dendral-Platform#939: "Add the storage resource". |
| P6 | Nothing proves that Coolify's database restores with its old APP_KEY. | COVERED | Dendral-Platform#934 | Plan: "check the MAC of one encrypted row with `APP_KEY`". |
| P7 | The rebuild keys live only on the laptop. | PARTLY | [Dendral-Platform#935](https://git.dendral.net/dendral/Dendral-Platform/issues/935) | Its Open Question leaves three passwords with no home off the laptop. |
| P8 | The deploy keys of two sites are hand-made. | COVERED | [Dendral-Platform#936](https://git.dendral.net/dendral/Dendral-Platform/issues/936) | Plan: "a key pair, its Coolify key and a read-only Gitea deploy key". |
| P9 | Nothing creates the server, Coolify or R2 storage from nothing. | PARTLY | [Dendral-Platform#832](https://git.dendral.net/dendral/Dendral-Platform/issues/832), [#679](https://git.dendral.net/dendral/Dendral-Platform/issues/679), #939 | Dendral-Platform#679 has no plan, so nothing builds the server and Coolify from code. |
| P10 | The altonatland state move to R2 is not confirmed. | COVERED | Dendral-Platform#832 | Success Criteria: "altonatland and conductor-landing show no change". |

## Proposed Cards

Each new Card names the claims that it ends, the open Card it could join instead, and the epic-test clause that it serves.

| # | Title | Claims | Why | Could join | Clause |
| :--- | :--- | :--- | :--- | :--- | :--- |
| 1 | The Stops keep one ci-running Stop while a prompt or a tell runs, and record the ender from `Known.ender`, instead of ending and starting it again | T10, T11, T12, T13 | Each split gives the TechLead a false item and the measures a false ender. | conductor#536 | 1 |
| 2 | Stops reads each Cause's words, pill, budget and column from one table, instead of four lists and a config map | T17, T18, C13 | Two lists already differ, and `pull-request-unlinked` never alerts anyone. | conductor#536 | 4, and 1 for T18 |
| 3 | The Board Sensor reads Draft Cards, run-again requests and orphaned jobs after a restart, instead of losing them | S15, S17, C7 | An empty start must lose no Stop, request or job. | conductor#545 Out of Scope names two of these Cards | 2 |
| 4 | The CommandPicker declares the Board columns once, and the Board Sensor alone writes the Column Fact, instead of eight hand lists and two writers | C9, C10, C12 | One declaration ends the drift that conductor#525 started to remove. | none | 4 |
| 5 | The StateKeeper computes the Performance measures from merges and Stops at each read, instead of saving them after each period | D3, D4, D5, D6, D7, S21 | The saved measures show empty or false values. | The drafted Measures Card "conductor#\<B\>" of conductor#569 | 3 |
| 6 | loop-and-state.md names each table as a Gitea copy, a job-queue record or a memory-only record, with its keeper, instead of "never stores a separate copy" | S18, S19, S20, S22, S23, X5, G19, G20, G21, G22, G23 | The Owner must decide each store once; then delete Cards follow. | conductor#545 step 4 | 3, 5, 6 |
| 7 | Oban retries a failed Gitea call, and the webhook gives the Build order, instead of an Adapter sleep loop and a 10 s reconcile | E9, E10, E11 | A webhook Card waits for the reconcile, and a sleep blocks a Command. | none | 4 |
| 8 | The CI runner uses an image with git and nodejs, and the code review keeps its pass across a pure master update | I4, I5, I6, I7 | Setup and repeated reviews take a third of each CI wait. | none | none: speed |

Additions to open Cards, with no new Card:

| Claim | Addition | Card |
| :--- | :--- | :--- |
| T14, T15 | Add a scenario: an owner-decision Stop of another repo reaches the TechLead's list. | conductor#534 |
| T16 | Add a scenario: a restart while the Engineer works gives no ci-failed Stop. | conductor#545 |
| C11 | Key starts, moves and reports from their params too, or name them in Out of Scope. | conductor#574 |
| E6 | Give the session start the guide text from a Sensor, not from `GitHost.file/3`. | conductor#526 |
| G16 | Delete the Event publisher promise from section 5, or name its test. | conductor#532 |
| G24 | Rename one 0020 decision record to its UTC time. | conductor#522 |
| P3 | Post the Owner's smoke run with `verify=pass`. | Dendral-Platform#932 follow-up |
| P7 | Answer the Open Question on the three passwords. | Dendral-Platform#935 |
| P9 | Write the plan of Dendral-Platform#679, so that card-lint passes. | Dendral-Platform#679 |

## Conflicts

1. **conductor#533 and conductor#545 disagree on the floor of Conductor's start.** conductor#533 step 4 keeps "`Known.began/2` keeps a Stop from starting before Conductor's start". conductor#545 step 3 deletes that floor and `known_from`. conductor#545 does not list conductor#533 as a blocker. The TechLead should drop the floor line from conductor#533, or order conductor#533 first.
2. **conductor#574 and conductor#526 change the same params with opposite effects.** conductor#574 hashes every param into the fix's fingerprint. conductor#526 adds the Card text and the Enforced Rules to the `fresh_start`, `review_code` and `find_shortcuts` params. Together, an edit of the Card text gives a second Fresh Start. conductor#574 rejected option A for that harm. conductor#574 also says that no Card changes `command_picker.ex`, but conductor#526 does.
3. **conductor#569 builds on a hand list of columns.** conductor#569 step 6 extends `dependency_reader.ex:42` `@board_columns`. That breaks the principle of conductor#525 that the CommandPicker alone holds the column order (claim C10).
4. **conductor#531 and conductor#536 treat `no-reason` in opposite ways.** conductor#531 step 1 maps "each other" Check to `no-reason`. conductor#536 deletes `no-reason` from `@causes`, and `config/config.exs:124` keeps its budget key.
5. **Overlap: conductor#531, conductor#533 and conductor#536 each rewrite one law property.** Each Card changes "no Card state falls to no-reason" in `test/laws/stops_laws_test.exs` with a different assertion. The TechLead should name the order in each Card.
6. **Dendral-Platform#756 and Dendral-Platform#936 make one deploy key in two ways.** Dendral-Platform#756 keeps a hand-made key by UUID. Dendral-Platform#936 lets Terraform make it. The TechLead should narrow Dendral-Platform#756 to the GitHub Actions secret.
7. **Dendral-Platform#832 and Dendral-Platform#939 create the backup storage in two ways.** Runbook step 3 of Dendral-Platform#832 makes `dendral-backups` by hand. Dendral-Platform#939 makes Terraform create it. The TechLead should change that runbook step.
