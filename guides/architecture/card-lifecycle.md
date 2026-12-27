# Card Lifecycle

## 1. Purpose and Goals

> "Everything that stops a Card is a bug." (the Owner, 2026-12-01)

This document explains how the Conductor moves a Card from an idea to merged code.

This design moves three goals forward:

- **Speed.** The Conductor runs the Checks from cheapest to most expensive, so it finds bad requirements before an Engineer starts to write code.
- **Reliability.** The StateKeeper calculates every Stage from recorded Facts, so a restart never loses progress or makes the state drift.
- **Legibility.** Every Card has the same four Stages and three Transitions.

The [decision log](../../docs/decisions/README.md) holds why each rule of this guide is as it is.

(checked by review: a Stage that the code keeps anywhere, instead of computing it from recorded Facts)

---

## 2. Stages

The Conductor tracks each piece of work as a Card on the GitHost. Every Card has one Stage:

1. **Draft:** The Stage of a Card that the Owner has not moved to Build, or with a Check of `DraftToBuild` that does not pass.
2. **Build:** The Stage in which a Card waits for an Engineer, and then the Engineer writes the code and opens a pull request.
3. **Review:** The Stage in which the Conductor reviews the pull request.
4. **Done:** The Stage of a Card after its pull request merged, by the Conductor or by a person.

The StateKeeper never stores a separate copy of a Card's Stage. When a Fact of a Card changes, the Conductor runs the Checks of the three Transitions in order: `DraftToBuild`, `BuildToReview` and `ReviewToDone`. The Card's Stage is the Stage before the first Transition with a Check that does not pass. A merged pull request ends the walk after `DraftToBuild` ([A merged pull request ends the walk](#a-merged-pull-request-ends-the-walk)); the walk then runs only `Shipped`, whose result does not change the Stage ([Shipped](#shipped)).

(checked by review: a Card's Stage kept in a field, a table or a process, instead of computed from recorded Facts)

---

## 3. Transitions and Checks

Each Transition moves a Card one Stage forward. Because the Conductor calculates the Stage from Facts, a Card shows an earlier Stage when a Check that it passed no longer passes.

Each Transition has a list of Checks, from cheapest to most expensive. The Conductor runs the Checks in order, cheapest first, so it receives feedback from a failed Check as soon as possible. It runs the Checks that only read Facts before the Checks that wait on outside work, such as the code review and the merge, and keeps the order inside each group. Each Check module follows the Check template ([Modules](modules.md#5-conductorcore-libconductorcore)).

After each walk of a Card with a pull request, the Conductor posts the result of each Check that it ran on the newest commit of the pull request: one commit status `conductor/<Check>`, such as `conductor/CIGreen`, with the state `success`, `failure`, or `pending` for a Check that waits. So the Owner sees on the pull request which Check stops the Card. The Conductor posts a result once for each commit, and again only when it changes. The Checks of `DraftToBuild` have no commit, so the Conductor does not post them. `CIGreen` reads only the statuses of CI, never the `conductor/` statuses.

A Check gives one of three results: Pass; Fail, when a party must fix something; or Wait, when the Check does not pass only because outside work still runs, such as CI in the queue, the code review or the merge. Each Check stops a Card until it passes: the walk stops at Wait as it stops at Fail (kept by `test/conductor/core/lifecycle/wait_test.exs`). A change of the walk or of a Check adds or changes the law that keeps this rule ([Changing Code](changing-code.md#each-change-of-the-core-comes-with-a-law)) (kept by `test/conductor/core_change_has_law_test.exs`). The Conductor posts Wait as `pending` with the description `waits`, or with the words of `CommentAnswered`, so a red `conductor/` status on a commit always means a failed Check.

### A merged pull request ends the walk

A merge is the Owner's approval ([The Owner's Two Approvals](#the-owners-two-approvals)). So when the Card's pull request merged and `DraftToBuild` passes, the Conductor runs no other Check that gates the Card: the Card is in `Done`. This is true for every merge: the Conductor's merge, or the Owner's merge by hand in `Build` or `Review`, with any CI result. A merged Card in `Draft` stays in `Draft`: the Owner's move into Build comes first. The Conductor then moves the Card into the `Done` column and ends its Engineer. It sends no fix after a merge: no red-CI message, and no Fresh Start.

For example, the Owner merges the pull request of a Card in `Build` before CI reports. At its next read, the Conductor moves the Card to `Done` and ends its Engineer.

### Shipped

A merge does not tell the Owner whether the change works live. So after the merge, the walk runs one more Check, `Shipped`, and keeps its result ([conductor#514](https://git.dendral.net/dendral/conductor/issues/514)):

1. The GitHost Sensor reads the merge commit of the pull request on master. For a Card whose `Success Criteria` name a smoke test (`Test: smoke`), it also reads the statuses on that commit: those of the CI jobs of master and those that a script posts, such as the smoke test that `dendral infra apply` posts. It reads no `conductor/` status.
2. `Shipped` passes a Card with no smoke test at once. It passes a green merge commit, fails a red one, and waits while the statuses are pending or none reported yet. It also waits while a CI job was cancelled and no other status is red: Gitea cancels the run of a commit of master at a newer commit, so that job has no result ([conductor#777](https://git.dendral.net/dendral/conductor/issues/777)) (kept by `test/conductor/adapters/git_host/gitea_test.exs`). No Command fixes it.
3. The Conductor posts its result on the merge commit as `conductor/Shipped`. A Fail also writes one warning on the Card that names each red status, once for each merge commit and set of red statuses.
4. The `card` query shows the result with the word of the Card's status pill: `Deploying` while `Shipped` waits, and `Shipped` when it passes.
5. The Board Sensor reads no Card in `Done`, and the Conductor runs `Shipped` again only when the Owner or the TechLead sends `run_check_again` with `Shipped`. That request reads the Card again first, so a smoke status that reported after the merge reaches the Check ([Run a Check Again](#run-a-check-again)).

"A merged Card ends its Engineer, and Shipped only warns in the Expand step": the result of `Shipped` never changes the Stage, so a merged Card is in `Done` and its Engineer ends at the merge, whatever its smoke tests give (kept by `test/laws/lifecycle_laws_test.exs`). A later Card makes a red `Shipped` keep the Card out of `Done`.

A Command whose goal is done succeeds. A merge job or an update job that runs after the pull request merged ends as a success at that try, so Oban does not run it again ([conductor#307](https://git.dendral.net/dendral/conductor/issues/307)). A newer job of a newer commit may have merged it, or Gitea may have merged it and answered an error. A merge job of a Card with no pull request stops: the walk stops at `PullRequestOpen` first, and the Engineer opens one (kept by `test/features/conductor_307_test.exs`).

A merge that Gitea refuses for a branch behind master updates the branch from master, and goes on: CI runs on the new commit, and the walk merges it. The merge reads the pull request again after each refusal, so a branch that another merge in the same second left behind master gets its update at that try, not at an Oban retry hours later ([conductor#308](https://git.dendral.net/dendral/conductor/issues/308)) (kept by `test/features/conductor_308_test.exs`).

"A merge of an old commit ends with no second try": when the branch has a newer commit than the one the merge names, the merge stops. It merges nothing, updates no branch and gives no `conductor-error` Stop. The walk merges the new commit when its Checks pass ([conductor#728](https://git.dendral.net/dendral/conductor/issues/728)) (kept by `test/conductor/commands/merge_pull_request_test.exs`).

```mermaid
flowchart LR
  subgraph DRF[Draft]
  end

  subgraph DTB[DraftToBuild]
    direction TB
    DMB[MovedIntoBuild]
    DNB[NoBlockers]
    DSV[SpecValid]

    DMB-->DNB
    DNB-->DSV
  end

  DRF-->DTB

  subgraph BLD[Build]
  end

  DTB-->BLD
  
  subgraph BTR[BuildToReview]
    direction TB
    BNB[NoBlockers]
    BPR[PullRequestOpen]
    BND[NotDraft]
    BCM[CommitMatches]
    BNC[NoConflicts]
    BRN[ReviewNotFailed]
    BET[EpicTestMatchesFeature]
    BRC[RequiredChecksReported]
    BCE[CIEnded]
    BCI[CIGreen]
    BNS[NoShortcuts]
    BCR[CodeReviewPassed]
    BRV[Reversible]
    BMC[MasterCurrent]

    BNB-->BPR
    BPR-->BND
    BND-->BCM
    BCM-->BNC
    BNC-->BRN
    BRN-->BET
    BET-->BRC
    BRC-->BCE
    BCE-->BCI
    BCI-->BNS
    BNS-->BCR
    BCR-->BRV
    BRV-->BMC
  end

  subgraph REV[Review]
  end


  BLD-->BTR
  BTR-->REV

  subgraph RTD[ReviewToDone]
    direction TB
    PM[PullRequestMerged]
  end

  REV-->RTD

  subgraph DON[Done]
  end

  RTD-->DON
```
 The Conductor runs each Check in order:

- When a Check gives **Pass**, the Conductor runs the next Check.
- When every Check of a Transition gives **Pass**, the Conductor moves the Card to the next Stage.
- When a Check gives **Fail**, the Conductor stops the walk, and the CommandPicker picks the fix Command of that Check.

```mermaid
flowchart TB
  NX[next Check]
  subgraph CS[ ]
    direction TB
    CH[Check]
    P{Pass}
    F{Fail}
    FX[CommandPicker picks the fix]

    CH-->P
    CH-->F
    F-->FX
    FX-. via the Sensor and the StateKeeper .->CH
  end
  P-->NX
```
### The Owner's Two Approvals

The Owner approves a Card in two places only:

1. **The move into Build.** The Owner's move into Build approves the Card as it is now. For a reversible Card, it also approves the merge: Conductor merges the Card when its checks pass.
2. **The merge of an Irreversible Card.** The Conductor does not merge a Card with the `change/irreversible` label, which it reads by that full scoped name only, until the Owner approves the merge. Only the Owner removes the label (kept by `test/conductor/core/lifecycle/reversible_test.exs` and `test/conductor/core/merge_gate_test.exs`).

"Once Irreversible, the Owner approves the merge": the Conductor merges a Card that ever had the label only after the Owner approves, whoever takes the label off ([conductor#759](https://git.dendral.net/dendral/conductor/issues/759)) (kept by `test/conductor/core/lifecycle/reversible_test.exs` and `test/laws/lifecycle_laws_test.exs`). The Conductor reads each change of the label from the history of the Card on the GitHost, so a restart gives the same answer. The approval comment or the comment of the change, and the text of the Card's Stop, say that the Card had the label (kept by `test/features/conductor_759_test.exs`).

The Owner approves the merge of an Irreversible Card with the grant line "merge <repo>#<n>" in the TechLead's chat ([conductor#652](https://git.dendral.net/dendral/conductor/issues/652)). The TechLead spends the grant with the tool `approve_merge`, and the Authorizer refuses the tool when no live grant names the Card. The Conductor then writes one merge approval comment on the Card, and reads it back into the approval of the move, so a restart reads the same grant. A move back to `Draft` withdraws it with the approval. After the grant, the Card follows the path of a reversible Card: its turn of the merge queue, one branch update, one CI run, and the merge by the Conductor (kept by `test/features/conductor_652_test.exs`). The Owner can still merge the pull request by hand in Gitea.

No branch update for a Card that waits on the Owner. `Reversible` comes right before `MasterCurrent`, so the merge queue never holds an Irreversible Card with no grant, and the Conductor runs no update or CI for it while master moves (kept by `test/laws/lifecycle_laws_test.exs`).

The Owner moves a Card into Build by a drag on the Board, or by the grant line "move <repo>#<n> into Build" in the TechLead's chat, also from the phone ([Tool Policy, section 4](tool-policy.md#4-the-owners-override)). The line names one Card or several. The TechLead then moves each Card with the tool `move_into_build`, and Conductor logs the move with the Owner's line as its Reason. A move into Build by the grant approves the Card as the Owner's own drag does, since Conductor reads the approval from the column alone. The Authorizer ([conductor#72](https://git.dendral.net/dendral/conductor/issues/72)) proves that the line comes from the Owner, and refuses the move into Build when no live grant names the Card. No other grant approves a Card. (kept by `test/features/conductor_325_test.exs`)

The approval of a move into Build is a marker comment on the Card. At its first read of the moved Card, the Conductor writes one approval comment. The comment names the move, the Story digest, the label and the locked files that the Card names. The Conductor then reads the approved inputs back from that comment, so a restart reads the same approval. A move back to `Draft` withdraws the approval, and the next move into Build writes a new approval comment ([conductor#543](https://git.dendral.net/dendral/conductor/issues/543)) (kept by `test/conductor/core/approval_test.exs`).

An approval ends at each move to `Draft`, also over a restart. The Conductor reads the moves of the Card from the GitHost: a move by a person after the approval comment ends that approval, with the grant of its merge ([conductor#740](https://git.dendral.net/dendral/conductor/issues/740)) (kept by `test/laws/lifecycle_laws_test.exs`).

When the Story, the label or a locked file changes after the move, the Conductor writes one comment on the Card. The comment contains the key of the change. The Conductor goes on with the Card. The Owner stops the Card with a move back to `Draft`.

A reported change is never reported again. The Conductor reads the keys of the change comments since the approval, and writes no comment for those keys, after a restart too (kept by `test/conductor/core/events/input_changed_test.exs`).

### DraftToBuild

Moves a Card from `Draft` to `Build`.

| Order | Check | What the Conductor Verifies |
| :--- | :--- | :--- |
| 1 | `MovedIntoBuild` | The Owner moved the Card into the Build column. The move approves the Card ([The Owner's Two Approvals](#the-owners-two-approvals)). |
| 2 | `NoBlockers` | The GitHost lists no open blocker of this Card. |
| 3 | `SpecValid` | The Conductor ran syntactic validation on the Card spec, and recorded Pass. |

**The Conductor keeps a blocked Card in Draft.** When the walk of a Card that the Owner moved into Build stops at `NoBlockers`, the Conductor keeps the Card in `Draft` and starts no Engineer. Its Stop has the Cause `blocked`. When the Stop passes its time budget, it becomes a Delay. The Delay's comment names each open blocker, its column and its days there. It says "it waits on the Owner" for a blocker in `Draft`. The Owner gets no alert of the blocked Card, as only the blocker can move ([conductor#695](https://git.dendral.net/dendral/conductor/issues/695)) (kept by `test/features/conductor_695_test.exs`). Once each blocker is closed, the Conductor goes on with the Card by itself.

**The TechLead links and unlinks a blocker.** The TechLead makes a Card wait on another Card with the tool `link_blocker`, and ends a stale wait with the tool `unlink_blocker`, also when the Owner is on the phone ([conductor#338](https://git.dendral.net/dendral/conductor/issues/338)). Conductor writes the dependency with its own Git host token. At the next pass the GitHost Sensor reads the blockers again, so the `blocked` Stop of an unlinked Card ends and the Card goes on. A second link of the same pair, or an unlink of a pair that is not linked, changes nothing. Only the Owner, the TechLead and Conductor itself change a dependency: the Authorizer refuses an Engineer (kept by `test/features/conductor_338_test.exs`).

**File overlap is a warning.** When an Engineer of another Card in Build changed a file that this Card names, the Conductor posts a warning on the Card that names the other Card and the files. The warning never stops the Card.

**Which Card is next for an Engineer.** The Engineer limit, a runtime Setting that the Owner saves ([UI and Operations](ui-and-operations.md#3-controls-and-token-tracking)), sets how many Engineers run at one time. A Card in `Build` waits until fewer Engineers than the limit run (kept by `test/features/conductor_203_test.exs`, scenario "A Card waits at the limit", and the property test of `CommandPicker.admit/1` in `test/conductor/core/command_picker_test.exs`). A waiting Card never goes back to `Draft`.

The top waiting Card of the `Build` column, in the Owner's Board order, gets the next Engineer (kept by `test/features/conductor_203_test.exs`, scenario "The top waiting Card starts when an Engineer ends"). The Conductor gives the Engineers their turns at each pass of the board reconcile and of the Engineers Sensor, and when a Card's Walk steps into Build: the CommandPicker picks StartEngineer for each top waiting Card while fewer Engineers than the limit run, not for each Event of the Card. "Only the newest BuildOrder Fact sets the Build order": a Card that a webhook reads into Build waits for the next board reconcile, within 10 seconds, which puts it at its place on the Board ([conductor#525](https://git.dendral.net/dendral/conductor/issues/525)) (kept by `test/conductor/runtime/engineer_queue_test.exs`). The Conductor starts the Engineer wherever the Walk stops, also when the Card has an open pull request from earlier work. "A Card whose work goes on has an Engineer, or waits in the Build queue for one" (kept by `test/features/conductor_203_test.exs`). "Conductor starts an Engineer only for an open Card": a closed Card is still in the `Build` column, but it is not in the Build queue. When someone opens it again, Conductor puts it back into the queue at its Board place ([conductor#741](https://git.dendral.net/dendral/conductor/issues/741)) (kept by `test/conductor/runtime/engineer_queue_test.exs`). An Engineer that exits, crashes or dies in a reboot while its Card's work goes on frees its place, and the Conductor puts its Card back into the Build queue at its Board place. The Conductor then starts the Engineer again in the Card's own clone, with no step of the TechLead ([conductor#654](https://git.dendral.net/dendral/conductor/issues/654)). A session ended when an Engineers Fact named it and a later Fact does not, or when it started before the first pass of the Conductor after its start. A start whose session no Engineers Fact named yet still starts: past the start budget the Conductor gives its Card the Stop `engineer-not-started`. Each start names the session that it follows, so the Conductor starts one Engineer for each end. "The Engineer limit bounds every start" (kept by the property test of `CommandPicker.admit/1` and `CommandPicker.after_end/2` in `test/conductor/core/command_picker_test.exs`, and by `test/conductor/inputs/api/restart_engineer_test.exs`). The TechLead's `restart_engineer` keeps the limit too. While the limit is full, the Conductor refuses a restart of a Card whose Engineer does not run, and its reply names the Card's place in the Build queue. The Build queue then starts that Engineer in its turn. A restart of a running Engineer ends one session and starts one, so it runs at a full limit ([conductor#672](https://git.dendral.net/dendral/conductor/issues/672)) (kept by `test/conductor/inputs/api/restart_engineer_test.exs`). The crash bound: when the Conductor started a Card's Engineer 4 times in a row and each of the first 3 sessions ended within 30 minutes of its start, the Conductor takes the Card out of the Build queue. Its Stop `engineer-keeps-dying` asks the TechLead. A restart by the TechLead starts the count again (kept by `test/conductor/core/events/build_queue_test.exs`). Before the Conductor starts an Engineer, it asks whether one runs on the Card already. So the Conductor starts only one Engineer for a Card, also after a restart of the Conductor.

**Which Card merges next.** Each merge to master leaves the other green branches of its repo behind master. The Conductor merges a green, reviewed Card at once, with no turn in the queue, when it shares no code file with the new part of master ([conductor#777](https://git.dendral.net/dendral/conductor/issues/777)):

- "A merge without a second CI run shares no code file with the new part of master" (kept by `test/laws/merge_without_second_ci_test.exs`). Text is no code file. When Conductor cannot read the files, the second CI run stays.
- "A red master allows no merge without a second CI run." The CI of the newest commit of master must be green or run (kept by `test/laws/merge_without_second_ci_test.exs`).
- PR QA tests each new commit of master after the merge. When it fails, the TechLead's to-do list names the failed jobs and each Card that merged since the last green master (kept by `test/features/conductor_777_test.exs`).
- The merge compares the branch with master once more right before it merges, because another merge may have moved master (kept by `test/conductor/commands/merge_without_second_ci_test.exs`).
- The setting `MERGE_WITHOUT_SECOND_CI` of `.env.example` names the repos that merge this way.

Conductor updates and tests only one of the other green branches again: the next to merge ([conductor#548](https://git.dendral.net/dendral/conductor/issues/548)). The merge queue of a repo holds its Cards whose Walk stops at `MasterCurrent`, so it holds only Cards whose code review passed. The queue keeps the Owner's Board order of the `Build` column, so the Owner chooses what merges next. A green Card of the `Review` column can fall behind master. It comes first, because it was next to merge. The Build order never names it (kept by `test/conductor/core/events/build_queue_test.exs`). The CommandPicker picks UpdateBranch for the top Card of each repo's queue while no Card holds that repo's turn. It picks at the same passes that give the Engineers their turns. "At most one update_branch per repo at a time, and only for the head of that repo's merge order" (kept by `test/laws/support/command_picker_laws.ex` and `test/laws/support/lean/CommandPickerLemmas.lean`). "A green branch behind master gets no update from its own Event". The stop at `MasterCurrent` names no fix fingerprint, so only the queue updates the branch (kept by `test/laws/lifecycle_laws_test.exs`). A request to run `MasterCurrent` again still updates the branch at once, and `NoConflicts` still sends a conflict to the Engineer.

The Card that Conductor updated holds its repo's turn until its new commit merges. While it holds the turn, CI runs on it, its passed code review carries to the new commit, or it waits in `Review` for its merge. The Conductor ends the turn of the Card in each of these cases:
- Its CI is red, so it goes to its Engineer.
- Master moves again.
- It merges.
- It waits on a person. This is a failed code review, a review that spent its fix tries, or an irreversible Card that waits on the Owner.

The next Card of the queue then gets its update within one pass (kept by `test/features/conductor_548_test.exs`). The Conductor gives each other Card the Stop `merge-waiting` until its turn. Until then, the Conductor does not update its branch, so CI does not run on it again.

**The limit follows the change failure rate.** The Owner chose this rule on 2026-12-04. The Conductor reads the change failure rate of the newest saved week, the last 7 days, from its Performance measures ([conductor#94](https://git.dendral.net/dendral/conductor/issues/94)): the share of merges that are a [failed change](../ubiquitous-language.md#performance-measures). Over the high threshold the limit goes down by one; under the low threshold it goes up by one. It moves once for each week, never below 1 and never above the maximum. Each move is one Event that the Owner sees on the Controls page, never one for each pass. The thresholds and the maximum are runtime Settings too (kept by `test/features/conductor_203_test.exs`, scenario "A high change failure rate lowers the limit by one, once").

**The Building label.** The Conductor adds the `Building` label to a Card when it spawns the Card's Engineer, and removes the label when the Engineer stops. The Stop Command removes it when the Conductor ends the Engineer of a Card whose work is over. At each Poller pass the StateKeeper looks at each Card in `Build` or `Review` whose work goes on. When no Engineer of the Card runs and no Command of it is in flight, the StateKeeper publishes an `EngineerEnded` Event. The Stop Command then removes only the label, once for each change of the Card's issue. It ends no Engineer then, and removes nothing when an Engineer runs on the Card again. The Card is in the Build queue until the Conductor starts its next Engineer ("Which Card is next for an Engineer" in [DraftToBuild](#drafttobuild)). "Conductor removes the Building label of each Card whose work goes on and with no Engineer, also after a restart" (kept by `test/features/conductor_202_test.exs`). "The end of an Engineer is a level, not a change" (kept by `test/conductor/core/events/engineer_ended_test.exs`). So an Engineer that ends while the Conductor is down loses its label at the first pass after the start. A restart of the Engineer keeps the label: the `RestartEngineer` Command is in flight while no session runs. The next start of the Card's Engineer adds the label again. The label only shows the Owner which Cards in `Build` have an Engineer. The Conductor never reads the label to decide anything. The `Now:` labels and the `Delay` label show the Owner what a Card is doing ([UI and Operations](ui-and-operations.md#2-displays-and-the-progress-page)); the Conductor never reads them either.

### BuildToReview

Moves a Card from `Build` to `Review`.

| Order | Check | What the Conductor Verifies |
| :--- | :--- | :--- |
| 1 | `NoBlockers` | The GitHost lists no open blocker of this Card. |
| 2 | `PullRequestOpen` | The Engineer opened a pull request for the Card. A merged pull request ends the walk before this Check. |
| 3 | `NotDraft` | The Engineer removed `WIP:` from the pull request title. |
| 4 | `CommitMatches` | The GitHost reported the check results for the newest commit of the pull request. A pull request with no reported commit does not pass it: it gives Wait, so an old saved row never lets CI of an older commit count for the newest ([conductor#408](https://git.dendral.net/dendral/conductor/issues/408)). |
| 5 | `NoConflicts` | The GitHost reports no merge conflict between the pull request and master. Its fix is UpdateBranch, as for `MasterCurrent`: the GitHost refuses the update, and the conflict goes to the Engineer as one line for each commit. |
| 6 | `ReviewNotFailed` | The Conductor's code review did not fail the newest commit while fix tries are left. On a failed review, the Card shows in `Build`, and its fix is a [Fresh Start](#the-fresh-start) that names the review comment. |
| 7 | `EpicTestMatchesFeature` | The Card is in no open Epic, the milestone of its repo whose description contains a Feature, or the Epic test on its branch contains the Scenarios of the newest Epic Feature ([Epic done](#epic-done)). |
| 8 | `RequiredChecksReported` | Every check that master requires reported a status on the newest commit. The required checks are the jobs of the repo's CI files (`.gitea/workflows/`) on master that run on a pull request, with no hand-kept list. A job whose `paths:` or `paths-ignore:` filter matches no file that the pull request changes never starts, so it is not required ([conductor#449](https://git.dendral.net/dendral/conductor/issues/449)) (kept by `test/features/conductor_449_test.exs`). RequiredChecksReported fails closed: a pull request whose changed files Conductor cannot read keeps every job required (kept by `test/conductor/adapters/git_host/gitea/required_checks_fail_closed_test.exs`). No job of such a file needs a job that each pull request skips, as that job never reports ([conductor#402](https://git.dendral.net/dendral/conductor/issues/402)) (kept by `test/features/conductor_402_test.exs`). Until each one reports, the Conductor waits. It also waits while it has not read the required checks of an open pull request ([conductor#408](https://git.dendral.net/dendral/conductor/issues/408)). When the time "No CI started after" passes first, and no job of the commit runs, the Card's `ci-running` Stop names each check with no status (kept by `test/conductor/runtime/no_ci_started_test.exs`). That time runs from Gitea's time of the newest push to the pull request, so a restart of Conductor keeps its end ([conductor#533](https://git.dendral.net/dendral/conductor/issues/533)) (kept by `test/laws/stops_laws_test.exs`). A job that needs other jobs of the same run has no status until they end, so a running job keeps the wait ([conductor#527](https://git.dendral.net/dendral/conductor/issues/527)). "A to-do item needs the TechLead": while a required check of the commit runs, Conductor times no check of it, and the wait runs from the later of the push and the newest end of a required check. So a job that waits its turn after the other jobs end gets its full wait ([conductor#673](https://git.dendral.net/dendral/conductor/issues/673)) (kept by `test/conductor/core/stops_test.exs`). A branch behind master passes: master's CI files can name a job that the branch does not run yet, so the walk goes on to `MasterCurrent`, whose update ends that wait ([conductor#516](https://git.dendral.net/dendral/conductor/issues/516)) (kept by `test/features/conductor_516_test.exs` and `test/laws/lifecycle_laws_test.exs`). |
| 9 | `CIEnded` | CI ended on the newest commit: the GitHost reports it green or red. While CI runs, or before it starts, it gives Wait: no Command fixes it, and the Conductor waits. |
| 10 | `CIGreen` | Every check that master requires reported on the newest commit, and the GitHost reports that every CI check of it passed. Only a status that a CI job wrote is a CI check: a status that a person or a script wrote does not count. The Card names each missing check. Its fix is TellEngineer ([Red CI](#red-ci)). |
| 11 | `NoShortcuts` | The Engineer removed every shortcut tag that the Card fixes. |
| 12 | `CodeReviewPassed` | The Conductor's code review passed the newest commit against the Card's requirements and the guides. Its fix runs the review, once for each commit. It allows 2 fix tries: when the review of the third commit still blocks, no Command fixes it, and the Conductor keeps the Card in `Build` until the TechLead decides ([Validation and Review](validation-and-review.md#5-code-review)). |
| 13 | `CommentAnswered` | The Card's running Engineer ended the turn that read the newest [Comment](../ubiquitous-language.md) of the Owner or the TechLead. While Conductor has not typed the Comment yet, or the turn that read it goes on, it gives Wait. No Command fixes it: the Engineer acts. With no running Engineer it passes. |
| 14 | `Reversible` | The Card never had the `change/irreversible` label, the Owner granted its merge, or the Owner merged its pull request ([The Owner's Two Approvals](#the-owners-two-approvals)). An Irreversible Card with no grant waits here, in `Build`, on the Owner: no Command fixes it, and the Card's Stop is `owner-decision`. |
| 15 | `MasterCurrent` | The GitHost reports that the branch has the newest master, or the Card needs no second CI run ([conductor#777](https://git.dendral.net/dendral/conductor/issues/777)): see "Which Card merges next". The GitHost asks the Git host whether the head lacks a master commit. It does not trust a stored merge base, because the Git host can store it late after a push. When the branch is behind and needs the second CI run, the merge queue updates it from master in its turn. Only the next green branch of each repo gets the fix UpdateBranch, once for each newest commit and master commit. CI then runs on the new commit (see "Which Card merges next"). When the Git host refuses an update and a fresh read shows that the branch contains master, the update ends as done. When the read shows the branch still lacks master, the GitHost sends no second update. The Command fails, and ObanUniqueJob tries it again 5 minutes later, as for every Command ([conductor#588](https://git.dendral.net/dendral/conductor/issues/588)) (kept by `test/features/conductor_588_test.exs`). So a merge of another Card never stops this one, and a branch with the newest master gives no Conductor error (kept by `test/conductor/adapters/git_host/gitea/update_branch_test.exs` and `test/conductor/core/master_current_test.exs`). A conflict goes to the Engineer as one line. It comes after `CIGreen`, so a red CI goes to the Engineer first. This Check and the compare of MergePullRequest are the only keepers of the rule that a pull request merges only with CI of its newest commit, and on the newest master or on a master that changed other files. No CI check fails a branch behind master, so the Engineer hears nothing when master moves (kept by `test/features/conductor_339_test.exs`). |

**The code review runs after the first green CI and before the branch update.** The walk runs `NoShortcuts` and `CodeReviewPassed` right after `CIGreen`, so the review sees only green code. They come before `MasterCurrent`, so a failed review costs no merge-queue turn and no second CI run ([conductor#630](https://git.dendral.net/dendral/conductor/issues/630)). A review takes about one minute, and an update costs a turn and a CI run, so `MasterCurrent` waits on outside work: the walk runs it last (kept by `test/laws/lifecycle_laws_test.exs`). A passed review carries over the branch update when master changed no input of the review ([Validation and Review](validation-and-review.md#5-code-review)) (kept by `test/conductor/core/lifecycle_test.exs`). So the `Review` column holds only Cards whose review passed, and a Card under review shows in `Build`. A restart keeps no copy of the review: the GitHost Sensor reads the review from Gitea before the pull request, so the first walk that sees the green pull request also sees its review (kept by `test/features/conductor_40_test.exs`).

**A merge waits until the Engineer ended the turn that read the newest comment.** A Card at `CommentAnswered` shows in `Build` and holds no turn of the merge queue. The commit status and the lane say "waiting for the Engineer to act on a comment". The Card has no Stop, because the Engineer acts. When the Engineer pushes a commit, the Conductor checks and merges that commit. A Comment that Conductor, an Engineer or a review wrote never counts. After a restart, the StateKeeper reads the unanswered Comments from the job queue and the state of the session ([conductor#696](https://git.dendral.net/dendral/conductor/issues/696)) (kept by `test/conductor/core/lifecycle/comment_answered_test.exs`).

### ReviewToDone

Moves a Card from `Review` to `Done`.

| Order | Check | What the Conductor Verifies |
| :--- | :--- | :--- |
| 1 | `PullRequestMerged` | The GitHost reports the Card's pull request as merged. Its fix is the merge, which the Conductor runs once every earlier Check passes. Until the merge, it gives Wait. |
| 2 | `Shipped` | The Card's smoke tests report green on the merge commit, or the Card names no smoke test ([Shipped](#shipped)). It runs after the merge, and its result never keeps a merged Card out of `Done`. No Command fixes it. |

A Card reaches `Review` only when every Check of `BuildToReview` passed: its code review passed, the Owner approved the merge of an Irreversible Card, and its branch passed `MasterCurrent`. `PullRequestMerged` and `Shipped` wait on outside work, so the walk runs them after the Checks that only read Facts. After the merge, the walk runs only `Shipped`, which reads the merge commit on master ([Shipped](#shipped)).

When the Engineer pushes a new commit to a pull request in `Review`, or its CI fails, a `BuildToReview` Check gives Fail. The Conductor then shows the Card in `Build` until that Check passes again. When a failed Check moves a Card back to an earlier Stage, the Conductor writes one comment on the Card with the Reason of the move back, such as "Moved back to Build: the branch at commit c0ffee1 is behind master." The Board column does not move back, because the Board moves forward only. After a new commit in `Review`, the Conductor only waits for CI, so it writes no comment. After green CI, the Conductor shows the Card in `Build` until the code review and the search for shortcut tags end. It writes no comment then either ([conductor#630](https://git.dendral.net/dendral/conductor/issues/630)) (kept by `test/conductor/core/events/moved_back_test.exs`). A failed code review never moves a Card back from `Review`: the Card passed its review before `Review`, and a later round only shrinks the blocking rows ([Validation and Review](validation-and-review.md#5-code-review)). The Reason also goes into the Action log of the Card ([Capacity](capacity.md#the-action-log)).

### Epic done

> An Epic is a milestone of the GitHost that the Conductor does not move through the Stages. The Epic states its goal
> as a Feature, and the Scenarios of that Feature are its definition of done. When a Card of the Epic merges, the
> Conductor reads the Epic's Feature, and when every Scenario passes, the Conductor closes the milestone.

The Owner groups Cards in a milestone. A milestone whose description holds a `gherkin` fence is an Epic, and that
fence is its Feature; each Card in the milestone is a Card of the Epic ([conductor#425](https://git.dendral.net/dendral/conductor/issues/425)).
No Card names its Epic in its text, so the milestone is the one list of the Epic's Cards, and the GitHost counts it.
A milestone with no `gherkin` fence is a plain milestone, and no Check reads it. A Card is in one milestone or none.
The Conductor names an Epic `<repo>#m<id>`, such as `conductor#m7`.

At each read of a Card, the GitHost Sensor reads its milestone and, for an Epic, the Epic test on the newest commit of
its pull request. A milestone that the Sensor cannot read gives one problem, and `SpecValid` fails the Card, so a Card
of an Epic never builds against a Feature that the Conductor has not read (kept by `test/conductor/inputs/sensors/git_host/epic_reader_test.exs`).
Syntactic validation fails each Card of an Epic whose Feature is not well formed, by the rule of a Card's Story
(kept by `test/conductor/core/epic_test.exs`). Every Engineer of a Card of the Epic gets the Feature in its first
instructions: the Feature that the Sensor read, which the CommandPicker puts into the start
([conductor#526](https://git.dendral.net/dendral/conductor/issues/526)). The Sensor sends the Epic before the Card
text. So the StateKeeper has the Epic when it reads the text and walks the Card into Build, and the start contains
the Epic (kept by `test/features/conductor_526_test.exs`).

The Scenarios run as the Epic test, named after the milestone: the feature file `test/features/epic-<repo>-m<id>.feature`
and its runner `test/features/epic_<repo>_m<id>_test.exs`, in the repo of the Card. A Scenario that does not pass yet
carries the `:gap` tag in the runner, and `mix test` leaves it out, so CI passes while the Epic is open. A `:gap` tag
never fails `EpicTestMatchesFeature`, and only an Epic test with no `:gap` tag closes the Epic (kept by `test/conductor/core/lifecycle_checks_test.exs`).
The first Card of the Epic writes the Epic test, and the next Card to reach `EpicTestMatchesFeature` after the Feature
changed updates it: the Check gives Fail, and its fix, NotifyEngineer, tells the Engineer once for each Feature and
Epic test.

When a Card of the Epic merges, and the Epic test on its merged commit contains the newest Feature and has no `:gap`
tag, the CommandPicker picks `close_epic`. CloseEpic writes one comment on the merged Card that names the commit and
links the milestone, then closes the milestone. It does nothing to a milestone that is closed already. Only Conductor itself and the Owner may close an Epic: the
Authorizer refuses an Engineer (kept by `test/conductor/commands/close_epic_test.exs`). The Sensor and CloseEpic
read and close the milestone through GitHost callbacks that name no Gitea term, and an Adapter calls no Core module, so
a second Git host, such as GitHub, needs only a new Adapter module (kept by `test/architecture/roadmap_names_no_git_host_test.exs`).

---

## 4. Fixes

When a Check gives `Fail`, the CommandPicker picks its fix. A fix is one of these:

- **A wait:** no Command. The Conductor waits for an Actor in the OutsideWorld, for example for the GitHost to finish CI.
- **A Command:** for example, a Command starts an Engineer, updates a branch from master, or runs the code review.
- **An act by a role:** a role does the fix, for example the TechLead fixes a Card spec that failed validation. The [TechLead's to-do list](ui-and-operations.md#2-displays-and-the-progress-page) shows the task.

A fix tries to make its Check pass, the best way: by the party that the design gives that fix to. Conductor stops a Card only for a decision that a person must make, and says that one decision. A stop cancels its Command's job, so the Command runs no more.

One rule bounds every fix:

> A fix Command runs once for each new input (its fingerprint). When a Card does not move past its Time budget, it is a Delay, and the Actor who ends its Stop acts. (kept by `test/laws/command_picker_laws_test.exs` and `test/conductor/core/fingerprinter_test.exs`)

- **Once for each new input:** ObanUniqueJob keys each Command by Card, Command and fingerprint, so it drops a repeat of the same input. A fix runs again only when its input changes, for example on a new commit. The Fingerprinter hashes the name of the fix Command and its input params into the fingerprint. Each fix Command declares which of its params are its input. The other params are context, such as the Card text. An update of a branch names its newest commit and the master commit that it lacks as its input ([conductor#574](https://git.dendral.net/dendral/conductor/issues/574)) (kept by `test/laws/command_picker_laws_test.exs` and `test/conductor/core/fingerprinter_test.exs`).
- **A Delay, not a count:** the Conductor counts no tries of a fix. When a Stop passes the Time budget of its Cause, the StateKeeper saves one Delay. The Conductor alerts the Owner once only for a Delay whose ender is the Owner. Each other Delay stays on the TechLead's to-do list ([conductor#650](https://git.dendral.net/dendral/conductor/issues/650)).
- **A Command runs at most 3 times, then stops with a Delay:** a Command that fails gets 3 tries, 5 and then 25 minutes apart, so all 3 end within 30 minutes of the first. After the 3rd failed try Oban discards its job and runs it no more. Its `conductor-error` Stop stays open, and becomes a Delay at the end of its Time budget. A new input that picks the Command again gives it 3 new tries ([conductor#309](https://git.dendral.net/dendral/conductor/issues/309)) (kept by `test/features/conductor_309_test.exs`).
- **Two built limits:** the [Fresh Start](#the-fresh-start) counts failed commits, and the code review counts the commits that it reviewed.

(checked by review: a try counter on a fix, or a Stop for a cause that needs no decision of a person)

### Stop Causes

Each Stop has one [Cause](../ubiquitous-language.md#stops). Some Causes also give the Stop a text, so the Owner and the TechLead see the reason of the Stop with no server log.

The budget keys in config (`config :conductor, Conductor.Core.Stops, budgets:`) are the one list of Causes. A Stop of any other Cause cannot start. A new Cause needs one budget key and one row of the pill table in `Conductor.Core.Stops`, which also holds its words ([conductor#536](https://git.dendral.net/dendral/conductor/issues/536)). "Each budget key in config is one Cause, with its words and its pill" (kept by `test/conductor/core/stops_test.exs`). "The laws draw each Cause from the budget keys in config" (kept by `test/laws/stops_laws_test.exs`).

"Each stopped state is true now and names someone who can end it". Each time of a Stop comes from Gitea, the job queue or the Engineer's hooks, so a restart gives the same Stops. The merge budget counts from the green CI. The job queue holds each merge that Conductor ran, so a restart gives no false `merge-not-run` ([conductor#545](https://git.dendral.net/dendral/conductor/issues/545)). "Each Stop names the one Actor who ends it": one function, `Known.ender/2`, names it, and the words of the Cause, the two to-do lists, the TechLead's need to act and the Owner's email read only it ([conductor#650](https://git.dendral.net/dendral/conductor/issues/650)). The Owner ends `owner-decision` and `not-acknowledged`. CI ends `ci-running` only while CI can still start. The Build queue ends `engineer-waiting` and `merge-waiting`. Conductor ends `logged-out` until its one restart of the Engineer. The blocker ends a `blocked` Stop, also a blocker in Draft that waits on the Owner's move. The TechLead ends it when a blocker is in no column of the Board ([conductor#695](https://git.dendral.net/dendral/conductor/issues/695)). The TechLead ends each other Cause, such as `tech-lead-decision` and `guard-refused`. So a `ci-running` Stop past "No CI started after" needs the TechLead ([conductor#516](https://git.dendral.net/dendral/conductor/issues/516)) (kept by `test/laws/support/stops_laws.ex`, `test/laws/stops_laws_test.exs`, `test/laws/support/lean/StopsLemmas.lean` and `test/conductor/core/stops_test.exs`). "A Stop that no person ends names the ender of its Cause": when no prompt, no dialog answer and no close of the Card ends a Stop, the StopRecorder records CI, the Build queue or Conductor as its ender. So CI's end of a `ci-running` Stop names `ci`, also after a later hook of the Engineer ([conductor#536](https://git.dendral.net/dendral/conductor/issues/536)) (kept by `test/laws/stops_laws_test.exs`).

"A Stop's Cause matches the Check that stops the walk". The Rules read the Cause of a Stop from the Check that stops the walk of the Card, and never from the raw Facts again. `RequiredChecksReported` and `CIEnded` give `ci-running`, and `CIGreen` gives `ci-failed`. `CodeReviewPassed` with Fail gives `tech-lead-decision`, and `Reversible` with Wait gives `owner-decision` ([conductor#652](https://git.dendral.net/dendral/conductor/issues/652)). `NoBlockers` gives `blocked`, and `SpecValid` gives `spec-invalid`. `NotDraft`, and `NoShortcuts` with Fail, give `tech-lead-decision` ([conductor#794](https://git.dendral.net/dendral/conductor/issues/794)). So a branch behind master, which passes `RequiredChecksReported`, gets no `ci-running` Stop for a job that master added ([conductor#531](https://git.dendral.net/dendral/conductor/issues/531)) (kept by `test/laws/support/stops_laws.ex`, `test/laws/support/lean/StopsLemmas.lean` and `test/laws/stops_laws_test.exs`). "Given any Facts of a Card in Build or Review whose walk stops at a Check, when no Command of the Card is queued or runs past the acting budget, then the Card has an open Stop" (kept by `test/laws/stops_laws_test.exs`).

- **`ci-running`:** Conductor waits for the CI of one push. "A ci-running Stop stays open until CI ends or a newer push comes": a turn of the Engineer or a Command within the acting budget does not end it. So the Progress page shows "CI" also while the Engineer answers a Comment. A newer push ends it at the time of the push, and the wait on the new CI is a second Stop. A dialog or a question of the Engineer and a `conductor-error` still end it. A Stop past "No CI started after" ends at the Engineer's next prompt ([conductor#747](https://git.dendral.net/dendral/conductor/issues/747)) (kept by `test/laws/stops_laws_test.exs`).
- **`owner-decision`:** the Owner's own approval: the merge of an Irreversible Card in Review with green CI, a permission dialog of the Engineer, or a red CI whose failed jobs each name an Owner step ([Red CI](#red-ci), step 6). The text of a red CI's Stop names each step, and "Each Stop names the one Actor who ends it": here the Owner (kept by `test/conductor/core/stops_test.exs`). Its words are "waiting on the Owner", and its pill shows "Owner".
- **`tech-lead-decision`:** the TechLead decides ([conductor#650](https://git.dendral.net/dendral/conductor/issues/650)). It has five sources:
  1. The newest comment on the Card is a question of its idle Engineer.
  2. A code review still blocks after its last fix try.
  3. An idle Engineer of a Card in Build has no pull request and no CI.
  4. An idle Engineer of a Card in Build must still end the draft of its pull request, or remove a shortcut tag.
  5. The turn of an Engineer of a Card in Build ended on an API error.

  The text of a question's Stop quotes the question, so the TechLead's to-do list contains it. The TechLead's answer on the Card ends the Stop, and Conductor types the answer into the Engineer's session between turns. Its words are "waiting on the TechLead", and its pill shows "TechLead" (kept by `test/features/conductor_650_test.exs`). Only the Engineer ends a draft, or removes a shortcut tag that the Card fixes. While the Engineer is idle, the text of the Stop names the pull request and that act ([conductor#794](https://git.dendral.net/dendral/conductor/issues/794)) (kept by `test/features/conductor_794_test.exs` and `test/conductor/core/stops_test.exs`). "A turn that ends on an API error is a Stop that the TechLead ends": the Stop starts at the end of the turn, its text names the error, such as `rate_limit`, and the next prompt ends it ([conductor#746](https://git.dendral.net/dendral/conductor/issues/746)) (kept by `test/conductor/core/stops_test.exs`).
- **`conductor-error`:** a Command of the Card failed, and Oban runs it again, or Oban stopped it after its 3 tries. The Stop ends when a newer job of the same Command of the Card completes ([conductor#309](https://git.dendral.net/dendral/conductor/issues/309)). A newer start or restart of the Card's Engineer, or a push after the second of the last try, ends it too: the new work supersedes the failed Command ([conductor#649](https://git.dendral.net/dendral/conductor/issues/649)) (kept by `test/conductor/runtime/failed_command_test.exs`). The text names the Command, its tries and its last error, with each secret removed ([conductor#284](https://git.dendral.net/dendral/conductor/issues/284)). The Delay comment and the to-do lists quote the text. From the text, the reader learns whether Oban runs the Command again. Conductor writes a new text when the tries or the error change.
- **`guard-refused`:** the AI Coding Tool's own guard refused a call that a line of the Card names, and the Engineer is stuck on it. The text quotes the refused call, the guard's reason and the Card's line ([conductor#222](https://git.dendral.net/dendral/conductor/issues/222)). The refusal is one of the Engineer's hooks, not a saved record. "No Card is stopped by a refusal that the Engineer moved past": the Engineer is stuck only while the refusal is its newest hook, or while it waits after the end of the turn right after the refusal. Each other later hook moves past it, so the Card shows its state from the current Facts, such as "No CI started on commit ... in time" ([conductor#512](https://git.dendral.net/dendral/conductor/issues/512)) (kept by `test/laws/stops_laws_test.exs` and `test/laws/support/lean/StopsLemmas.lean`).
- **`logged-out`:** the Engineer's session lost its Claude login. Claude Code ends the turn with a `StopFailure` hook and the error `authentication_failed` or `oauth_org_not_allowed`, in place of `Stop`. "A StopFailure with a login error makes the session logged out until its next prompt", or until a `StopFailure` of another error, which shows that the login works (kept by `test/conductor/core/engineer_state_test.exs`). The Stop starts at the end of the failed turn, and the Progress page shows the pill "Logged out". When the Stop shows, Conductor restarts the Engineer once, and the new session's start writes the login again. The prompt of the new session ends the Stop. Conductor does not restart the Engineer a second time when the login fails again. Then Conductor's own login is out of date. So the Stop waits on the TechLead, whose to-do list shows "logged out" ([conductor#564](https://git.dendral.net/dendral/conductor/issues/564)) (kept by `test/laws/stops_laws_test.exs` and `test/features/conductor_564_test.exs`). Conductor also copies its own Claude login to each running Engineer at each change of the login file, not on a timer (kept by `test/conductor/runtime/login_watch_test.exs`).
- **`engineer-waiting`:** the Card is in `Build`, no Engineer runs on it, and it waits its turn while the Engineer limit is full (see "Which Card is next for an Engineer" above). The to-do lists and the Progress page show it as "waiting for an Engineer". Its status pill shows "On deck". "A Card that waits for an Engineer has a Stop that names its place in the build queue, and no Delay": its text is "next" for the top Card of the build queue, else "2 ahead in the build queue". The text changes when its place changes. The place comes from the same list that starts the Engineers ([conductor#575](https://git.dendral.net/dendral/conductor/issues/575)) (kept by `test/laws/stops_laws_test.exs`). The Stop ends when the Card's Engineer starts. The Cause has no Time budget: a Card that waits on no person is no Delay, so the Owner gets no false alarm ([conductor#359](https://git.dendral.net/dendral/conductor/issues/359)) (kept by `test/features/conductor_359_test.exs`).
- **`merge-waiting`:** the Card is in `Build` and its CI is green. Its code review passed. Its branch is behind master. Other Cards are ahead of it in its repo's merge queue (see "Which Card merges next" above). Its Engineer is idle or ended. The to-do lists and the Progress page show it as "waiting to merge". Its status pill shows "Queued". Its text names its place, such as "2 ahead in the queue". The text changes when its place changes. The Stop ends when Conductor updates the branch of the Card. "A green Card that waits its turn has a Stop that names its place, and no Delay": the Cause has no Time budget. The merge queue ends the Stop, so no person must act ([conductor#548](https://git.dendral.net/dendral/conductor/issues/548)) (kept by `test/laws/stops_laws_test.exs`).
- **`engineer-not-started`:** Conductor started the Card's Engineer, and its session sent no hook within the start budget, 5 minutes (`start_budget` in config). Within the start budget the Card has no Stop: its Engineer starts, so a Card that leaves the Build queue never shows as stopped. Past it, the TechLead restarts the Engineer. The to-do lists show it as "Engineer did not start" ([conductor#472](https://git.dendral.net/dendral/conductor/issues/472)) (kept by `test/features/conductor_472_test.exs` and `test/conductor/core/stops_test.exs`). The start budget runs from the insert time of a `start_engineer` or `restart_engineer` job that Oban completed. That job must be the newest completed Command that moves the Card. The budget runs also while no `Engineers` Fact names the new session yet: the wait is on the Engineer, not on Conductor ([conductor#496](https://git.dendral.net/dendral/conductor/issues/496)). Oban keeps that time in its jobs table, so a restart of Conductor keeps the end of the budget ([conductor#533](https://git.dendral.net/dendral/conductor/issues/533)) (kept by `test/features/conductor_472_test.exs` and `test/features/conductor_496_test.exs`). The end of the budget moves later by the time that the API refused the Engineer's hooks: from the later of the start of Conductor and the start job, to the Card's first full read ([conductor#649](https://git.dendral.net/dendral/conductor/issues/649)) (kept by `test/features/conductor_649_test.exs` and `test/features/conductor_533_test.exs`).
- **`engineer-keeps-dying`:** the Card is in `Build`, no Engineer runs on it, and its Engineer keeps dying soon after its start: Conductor started it 4 times in a row, and each of the first 3 sessions ended within 30 minutes of its start. The Build queue holds the Card no more, so Conductor starts its Engineer no more (see "Which Card is next for an Engineer" above). The to-do lists show it as "Engineer keeps dying", and its pill shows "Dying". The TechLead reads why the Engineer dies, and restarts it ([conductor#654](https://git.dendral.net/dendral/conductor/issues/654)) (kept by `test/features/conductor_654_test.exs` and `test/conductor/core/stops_test.exs`).
- **`no-reason`:** no Card state gives it since [conductor#492](https://git.dendral.net/dendral/conductor/issues/492), and it has no budget key since [conductor#536](https://git.dendral.net/dendral/conductor/issues/536): only its words and its pill stay, for the Stops that it gave before. "No Card state falls to `no-reason`, and no two Stops of one Card overlap": a Card that no other Rule names waits on Conductor's next Command, and a new Stop never starts before the end of the Card's last Stop. (kept by `test/laws/stops_laws_test.exs` and `test/laws/support/stops_laws.ex`) The law covers the short moments after a move into Build, a start of the Engineer and a branch update: each names its waiter, and a pull request whose newest commit has no CI status yet waits on CI, `ci-running` ([conductor#496](https://git.dendral.net/dendral/conductor/issues/496)) (kept by `test/laws/stops_laws_test.exs`) Lean proves the laws of the steps that Lynx translates. (kept by `test/laws/support/lean/StopsLemmas.lean`) A Card with a Fact that the StateKeeper did not read yet starts no Stop: [a Fact can be unknown](loop-and-state.md#4-the-statekeeper) ([conductor#491](https://git.dendral.net/dendral/conductor/issues/491)) (kept by `test/conductor/core/stops_test.exs`).
- **Conductor acts:** no Stop of its own. "The Rules give each new state its waiter": a Check that Conductor itself cannot end names another Actor, so it never gives `conductor-error` ([conductor#794](https://git.dendral.net/dendral/conductor/issues/794)) (kept by `test/laws/stops_laws_test.exs`). While a Command that moves the Card is queued or runs, or while Conductor has not yet run its next Command for the Card, the Card has no Stop. Past the acting budget, 10 minutes (`acting_budget` in config), it gets `conductor-error`, whose text names the Command that hangs, or says that Conductor ran none. "Conductor is late from the end of one acting budget": one timer gives both `conductor-error` Stops, from the end of the budget ([conductor#536](https://git.dendral.net/dendral/conductor/issues/536)) (kept by `test/laws/stops_laws_test.exs`). A Card that waits on Conductor's next Command waits from the latest of the start of its state, its newest done Command and the Clock Fact that first shows the wait. The job queue holds that Command, so a restart keeps the wait ([conductor#545](https://git.dendral.net/dendral/conductor/issues/545)). The Clock Fact that first shows the wait is the end of the Card's newest Stop, or the Clock Fact at which the Rules end an open Stop of another Cause than `conductor-error`. So a cleared blocker gives no `conductor-error` from an old Command ([conductor#649](https://git.dendral.net/dendral/conductor/issues/649)) (kept by `test/features/conductor_649_test.exs`). So its `conductor-error` never claims a time that did not pass. Its text names that Command and its time ([conductor#496](https://git.dendral.net/dendral/conductor/issues/496)) (kept by `test/conductor/core/stops_test.exs`). An idle Engineer whose own background job runs waits on it, with no Stop. (kept by `test/conductor/core/stops_test.exs`) "The lane holds the field `acting`": the Command in flight and its start, which the status pill reads as data. (kept by `test/conductor/runtime/stop_recorder_test.exs`) A report of a Delay moves no Card, so it is no Command in flight.
- **`not-acknowledged`:** no Stop of its own, but an item of the Owner's to-do list. Conductor types the TechLead's to-do list into the TechLead's session when Conductor adds to the list a new item that needs the TechLead to act, and the TechLead's next turn reads it. Conductor never types during a TechLead turn: the typing waits for the end of the turn and asks again each 30 seconds (kept by `test/conductor/commands/tell_tech_lead_test.exs` and `test/features/conductor_275_test.exs`). A quiet item, `ci-running` within "No CI started after" or `engineer-waiting`, types nothing: the TechLead has nothing to do for it yet, so the Owner's chat with the TechLead stays quiet while CI runs ([conductor#446](https://git.dendral.net/dendral/conductor/issues/446)) (kept by `test/features/conductor_446_test.exs`). Each item still reaches someone before its time runs out: an item that needs action reaches the Owner as `not-acknowledged` when nobody reads it. A machine's quiet item needs action once its Time budget runs out, so Conductor types it then ([conductor#650](https://git.dendral.net/dendral/conductor/issues/650)) (kept by `test/features/conductor_446_test.exs`). Conductor puts a Wait that needs action on the Owner's list with this Cause, when the TechLead read no list with it within 10 minutes after it joined the TechLead's to-do list. An email tells the Owner ([UI and Operations](ui-and-operations.md#each-email-names-one-act-of-the-owner)). The wait starts when the Wait joins the list, not when Conductor types it, so a gone TechLead session, a turn that never ends, or a list that Conductor never typed alerts the Owner too ([conductor#275](https://git.dendral.net/dendral/conductor/issues/275)).

"Only the Actor who ends a Stop hears of it" ([conductor#650](https://git.dendral.net/dendral/conductor/issues/650)). A Delay of a Stop that the Owner ends emails the Owner ([UI and Operations](ui-and-operations.md#each-email-names-one-act-of-the-owner)), and goes on the Owner's to-do list. Each other Delay stays on the TechLead's to-do list and emails no one: the Owner hears of it only as `not-acknowledged`. A machine's Stop past its Time budget needs the TechLead to act. A `blocked` Card whose blocker is on the Board is a quiet item, so two Cards blocked by one Card give no item to act on. A blocker in no column needs the TechLead to act. Each Delay comment names who must act, by the same ender (kept by `test/conductor/core/stops_test.exs`, `test/laws/stops_laws_test.exs`, `test/features/conductor_650_test.exs` and `test/features/conductor_695_test.exs`).

### Red CI

When CI ends red on a commit of a Card's pull request, the Conductor tells the Card's Engineer once, so the Card never waits for a human to notice:

1. While CI runs, the Walk stops at `CIEnded`. It has no fix, so the CommandPicker picks no Command, and the Conductor waits.
   A cancelled job is no result while a newer job goes on: the GitHost Adapter then reports CI as `pending`.
2. When CI ends red (`failure` or `error`), the Walk stops at `CIGreen`. Its fix is **TellEngineer**, and its fingerprint is the newest commit. ObanUniqueJob keeps one TellEngineer for each Card and commit, however many Walks pick it.
3. The AI Session Adapter types a prompt into the Engineer's session. The prompt names the red commit, and tells the Engineer to call the tool `ci_log` with its Card, fix the cause and push. The tool answers the failed lines of each failed check, so the Command reads no status from the GitHost Adapter ([conductor#526](https://git.dendral.net/dendral/conductor/issues/526)). It tells the Engineer to skip the prompt when it pushed a newer commit already. The Adapter does not stop the Engineer's turn and does not clear its session, so a busy Engineer reads the prompt after its turn.
   The tool `ci_log` reads each log of a failed job with Conductor's own Git host token, and answers the test result line, each failure block and the last 50 lines of each (conductor#341). So the Engineer needs no Git host login or token, and no person reads a log by hand. Its answer is 40,000 characters or less, whatever size the logs are (kept by `test/features/conductor_341_test.exs`).
4. A push starts CI on the new commit, so the Walk stops at `CIEnded` again, with no extra rule.
5. The CommandPicker picks TellEngineer only while CI failed on fewer than two commits. From the second red commit, the Fresh Start replaces it, so the Engineer never gets both for one Event.
6. A red job can wait on a step that only the Owner runs, such as a write review whose PASS marker only the Owner posts. Such a job prints one line that starts with `OWNER STEP:` and names the step, such as `OWNER STEP: make approve PR=12`. The marker is generic: any repo prints it, and Conductor holds no rule of any repo ([conductor#674](https://git.dendral.net/dendral/conductor/issues/674)).
   - The GitHost Sensor reads the log of each failed job of a red commit once, and keeps the `OWNER STEP:` line of each job in the `PullRequest` Fact (kept by `test/features/conductor_674_test.exs`). The Sensor also reads the log of a job that fails later on the same commit. When that job names no Owner step, Conductor tells the Engineer (kept by `test/features/conductor_737_test.exs` and `test/laws/a_later_red_job_reaches_the_engineer_test.exs`).
   - "A read of the Board goes on after an error of one Card": when the Git host cannot give the log of a failed job, Conductor writes a warning and reads the next job and the next Card. The job counts as one with no Owner step, so Conductor waits for the Engineer. Conductor reads the missing log again after a minute ([conductor#737](https://git.dendral.net/dendral/conductor/issues/737)) (kept by `test/features/conductor_737_test.exs`).
   - When every failed job of the newest commit names an Owner step, the red CI waits on the Owner: Conductor gives the Card an `owner-decision` Stop whose text names each step, and the Owner ends it. Green CI on the newest commit ends the Stop (kept by `test/conductor/core/stops_test.exs`).
   - An Engineer gets a Fresh Start only for a failure it can fix: for such a commit, the CommandPicker picks no TellEngineer and no Fresh Start (kept by `test/conductor/core/command_picker_test.exs`). A red job with no `OWNER STEP:` line tells the Engineer as before.

### The Fresh Start

When CI fails on one commit of a Card's pull request, the Engineer fixes it, as [Red CI](#red-ci) says. When CI fails on a second commit of the same pull request, the Engineer gets a Fresh Start from the full context:

1. The failed commits of a pull request come from its commit statuses on Gitea (kept by `test/conductor/core/failed_commits_test.exs`). While CI on the newest commit failed, the GitHost Sensor reads each commit of the pull request whose CI failed, oldest first. The StateKeeper records that list as the `FailedCommits` of the Card, and adds nothing to it. So a restart keeps the count, and a commit that failed while Conductor was down counts. While CI passes or runs, the StateKeeper holds the list of the last red read.
2. When CI fails on a new commit, the StateKeeper publishes a `CardChanged` Event with the failed commits, also when the Walk does not change.
3. When the Card is in Build and CI failed on two or more commits, the CommandPicker picks the **Fresh Start**. Its fingerprint names the newest failed commit, so the Engineer gets one Fresh Start for each failed commit after the first.
4. The Fresh Start waits until the Engineer ends its turn, so it never stops a turn. Then the AI Session Adapter clears the Engineer's session and gives it its first prompt again. The first prompt tells the Engineer to read AGENTS.md first, then the Card in full: its story, its scenarios and its Definition of Done. Only then does the Engineer look at the code. Its branch and pull request may hold earlier work. The Engineer judges that work against the Card: it keeps what serves the Card and changes what does not.
5. Each Fresh Start names the reason for it. The prompt of red CI ([Red CI](#red-ci), step 3) follows the first prompt, names the newest failed commit and tells the Engineer to read the failed checks with `ci_log`. So the Engineer fixes the red checks, and never starts again from the Card alone while CI is red.

A failed code review also gives the Engineer a Fresh Start, once for each failed review: the first prompt comes with a second prompt that names the review comment ([Validation and Review](validation-and-review.md#5-code-review)). That Fresh Start replaces the Fresh Start of red CI for the same Event.

The StateKeeper counts failed commits, not fix tries. What happens at a third failure is a later Card.

### The end of an Engineer

When the work of a Card ends, the Conductor ends its Engineer, so the Owner's sidebar shows only the Engineers of Cards that are not done:

1. One rule says when the work of a Card is over: its Walk gives `Done`, the Card is in the `Done` column (also with no merge), the Owner takes the Card off the Board, or its issue is closed in any column. The Stops give `session-not-ended` by the same rule, once the Stop Command of step 2 is done and the session still runs ([conductor#491](https://git.dendral.net/dendral/conductor/issues/491)). The StateKeeper publishes a `WorkEnded` Event when the work ends. It publishes it again at each Poller pass that finds the Card's Engineer running, so an end that the Conductor missed, while it was down or a Sensor failed, still stops the Engineer. An Engineer runs only for a Card whose work goes on (kept by `test/conductor/runtime/work_over_law_test.exs`).
   A Card that the StateKeeper does not keep has no work end until the Board Sensor reads it from Gitea. The Engineers Sensor sends no Fact before the first Board read since the start ([conductor#689](https://git.dendral.net/dendral/conductor/issues/689)) (kept by `test/conductor/inputs/sensors/engineers_test.exs`). After that read, an Engineer can still run for a Card that the read did not give, such as a Card off the Board. So the Board Sensor reads the Card of each running Engineer that the StateKeeper does not keep, and the Card's column on Gitea decides ([conductor#541](https://git.dendral.net/dendral/conductor/issues/541)). A restart ends no Engineer whose Card's work goes on (kept by `test/conductor/runtime/work_over_law_test.exs`). Conductor ends an Engineer of a Card it does not hold only after it reads the Card from Gitea (kept by `test/conductor/runtime/state_keeper_restart_test.exs`).
2. For every `WorkEnded`, whether the Engineer runs or not, the CommandPicker picks the **Stop Command**. Its fingerprint is the Card, so ObanUniqueJob ends each Engineer once, however many passes pick it. When a session started after a stop ran, the next fingerprint also names that session, so a second Engineer of the Card gets a stop of its own ([conductor#741](https://git.dendral.net/dendral/conductor/issues/741)) (kept by `test/laws/command_picker_laws_test.exs`). A Command runs once per Card and cause (kept by `test/conductor/runtime/oban_unique_job_test.exs`).
3. For a Card off the Board, the EventBus first cancels the queued Commands of the Card, so no other Command runs for it.
4. The AI Session Adapter types `/exit` into the Engineer's session, so the AI Coding Tool quits and the Engineer leaves the sidebar. It ends the session only when the tool does not quit in time. With no session, it ends nothing. Then it deletes the Card's Linux user with its home and clone, whatever the clone holds: the Card's work lives in its pushed branch and its pull request. Each Card's Linux user lives only while its Card works (kept by `test/laws/every_work_end_deletes_the_user_test.exs`).

### Run a Check Again

A Check can keep a saved result that is wrong: an outside tool failed, a model call timed out, or a Fact came late.
The StateKeeper reuses the saved result while its fingerprint stays the same, so the Card would wait until an input
changes. So the Owner or the TechLead runs any Check of a Card again with one Command:

1. The Owner or the TechLead sends `run_check_again` through the API, with the Card and the name of the Check, such as
   `CodeReviewPassed`. The Authorizer refuses an Engineer.
2. The StateKeeper records the request as a Fact of the Card, with the time of the Clock. It finds the Check by its name
   in the list of the Checks, and refuses a name of no Check with that list.
3. The walk drops the saved result of that Check and runs the Check again.
4. When that Check stops the Card, the EventBus keys its fix with the time of the request, so ObanUniqueJob runs the
   fix once more, such as the code review. The code review then reviews the same commit again, even when a review of
   that commit exists ([conductor#322](https://git.dendral.net/dendral/conductor/issues/322)) (kept by
   `test/features/conductor_322_test.exs`). While CI failed on two or more commits, the Fresh Start replaces the tell
   of red CI, so the Fresh Start runs once more. A request to run a Check again runs its fix at each Stage where that
   Check stops the Card (kept by `test/laws/run_again_runs_the_fix_test.exs`).
5. A failed code review with fix tries left stops the Card at `ReviewNotFailed`, in Build. A request to run
   `CodeReviewPassed` again sets that review aside until a review answers the request: the code review runs again on
   the same commit, in Build, and its marker names the time of the request. Each Check stops a Card until it passes,
   so the new review gates the Card as any review does: a pass moves the Card on, and a failure keeps it in Build and
   gives its Engineer one more Fresh Start. So an answer in the pull request text gets a review with no new commit
   ([conductor#473](https://git.dendral.net/dendral/conductor/issues/473)) (kept by
   `test/features/conductor_473_test.exs`). A change of the Card's text after that failed review is such a request
   too, keyed with the digest of the new text, with no `run_check_again`: the review marker names the digest of the
   Card text that it read ([conductor#651](https://git.dendral.net/dendral/conductor/issues/651)) (kept by
   `test/features/conductor_651_test.exs`).
6. A request that runs nothing gets an answer that names the reason, not `ran_again`: the Check where the walk stops
   first, or the fix that has nothing new to run. The StateKeeper keeps no request for a Check that the walk does not
   reach, so no fix runs later on Facts that nobody asked about (kept by `test/features/conductor_473_test.exs`).

The StateKeeper keeps the request with the Card's Facts in memory. After the fix runs, the job queue holds the request
too: the fix job names the Check and the time of the request. At the first Fact of a Card after a restart, the
StateKeeper reads each request from there. So a request whose review waits in Oban keeps the Card at that Check
([conductor#545](https://git.dendral.net/dendral/conductor/issues/545)) (kept by
`test/conductor/runtime/state_keeper_restart_test.exs`). Each TechLead session gets the list of the Checks that it can
run again at its start: ClaudeCode writes a SessionStart hook into the TechLead's settings, and
the API answers that hook with the list.

---

## 5. Append-Only Marker Comments and Board Sync

The Conductor stores the history of each Card on its GitHost issue:

- **Append-only comments:** The Conductor writes validation results, change reports and merge records as HTML marker comments (`<!-- <kind> <field>=<value> -->`). The Conductor never edits an existing comment.
- **Signed markers:** "Conductor reads back only the markers that it signed". The last line of each marker comment that becomes a Fact is a signature of the Card and of the whole comment. So a marker that a session writes, copies or edits counts for nothing, and the TechLead's to-do list names its comment. The merge approval names the approval of the move that it belongs to. A marker with no signature counts only from before the time `signed_from` in config, and never as a merge approval ([conductor#760](https://git.dendral.net/dendral/conductor/issues/760)) (kept by `test/conductor/inputs/sensors/git_host/marker_reader_test.exs`).
- **The same Stage after each restart:** The GitHost Sensor turns the signed comments into Facts. After a restart, the StateKeeper reads the same Facts and calculates the same Stage.
- **Board sync:** The Board is one project on the GitHost. The Conductor acts only on the Cards of its Board, so it never touches a Card of another board. The Board has one column for each Stage. The Owner starts a Card by moving it from `Draft` to `Build` on the Board. The Owner withdraws a Card by moving it back to `Draft`. When the Owner withdraws a Card, the Conductor stops the Engineer. Then the Conductor deletes the Linux user of the Card with its home, its clone and its session, whatever the clone holds. The Card's work lives in its pushed branch and its pull request ([conductor#478](https://git.dendral.net/dendral/conductor/issues/478)). For every other column change, the Conductor moves the Card on the Board to the column of the Stage that the StateKeeper calculated. This move goes forward only, never back.
