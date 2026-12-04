# Card Lifecycle

## 1. Purpose and Goals

This document explains how the Conductor moves a Card from an idea to merged code.

This design moves three goals forward:

- **Velocity.** The Conductor runs the CheckSteps from cheapest to most expensive, so it finds bad requirements before an Engineer starts to write code.
- **Reliability.** The StateKeeper calculates every Stage from recorded Facts, so a restart never loses progress or makes the state drift.
- **Legibility.** Every Card goes through four Stages and three Transitions.

---

## 2. Stages

The Conductor tracks each piece of work as a Card on the GitHost. Every Card has one Stage:

1. **Draft:** The Stage of a Card that the Owner has not moved to Build, or whose `DraftToBuild` Check does not pass.
2. **Build:** The Stage in which a Card waits for an Engineer, and then the Engineer writes the code and opens a pull request.
3. **Review:** The Stage in which the Conductor reviews the pull request.
4. **Done:** The Stage of a Card after its pull request merged, by the Conductor or by a person.

The StateKeeper never stores a separate copy of a Card's Stage. When a Fact of a Card changes, the Conductor runs the Checks of the three Transitions in order: `DraftToBuild`, `BuildToReview` and `ReviewToDone`. The Card's Stage is the Stage before the first Transition whose Check does not pass. A merged pull request ends the walk after `DraftToBuild` ([A merged pull request ends the walk](#a-merged-pull-request-ends-the-walk)).

---

## 3. Transitions and Checks

Each Transition moves a Card one Stage forward. Because the Conductor calculates the Stage from Facts, a Card shows an earlier Stage when a Check that it passed no longer passes.

Each Transition has one Check. A Check is a list of CheckSteps, from cheapest to most expensive. Conductor runs CheckSteps in order, cheapest first, so it receives feedback from a failed CheckStep as soon as possible.

### A merged pull request ends the walk

A merge is the Owner's approval ([The Owner's Two Approvals](#the-owners-two-approvals)). So when the Card's pull request merged and `DraftToBuild` passes, the Conductor runs no other CheckStep: the Card is in `Done`. This is true for every merge: the Conductor's merge, or the Owner's merge by hand in `Build` or `Review`, with any CI result. A merged Card in `Draft` stays in `Draft`: the Owner's move into Build comes first. The Conductor then moves the Card into the `Done` column and ends its Engineer. It sends no fix after a merge: no red-CI message, and no Fresh Start.

For example, the Owner merges the pull request of a Card in `Build` before CI reports. At its next read, the Conductor moves the Card to `Done` and ends its Engineer ([the decision](../../docs/decisions/20261204203015-a-merge-ends-the-card.md)).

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

    BNB-->BPR
    BPR-->BND
    BND-->BCM
    BCM-->BNC
    BNC-->BRN
    BRN-->BET
    BET-->BRC
    BRC-->BCE
    BCE-->BCI
  end

  subgraph REV[Review]
  end


  BLD-->BTR
  BTR-->REV

  subgraph RTD[ReviewToDone]
    direction TB
    NB[NoBlockers]
    NH[NotHeld]
    PO[PullRequestOpen]
    CM[CommitMatches]
    MC[MasterCurrent]
    NS[NoShortcuts]
    RC[RequiredChecksReported]
    CI[CIGreen]
    CR[CodeReviewPassed]
    RV[Reversible]

    NB-->NH
    NH-->PO
    PO-->CM
    CM-->MC
    MC-->NS
    NS-->RC
    RC-->CI
    CI-->CR
    CR-->RV
  end

  REV-->RTD

  subgraph DON[Done]
  end

  RTD-->DON
```
 The Conductor runs each CheckStep in order:

- When a CheckStep gives **Pass**, the Conductor goes to the **Next Step**.
- When every CheckStep of a Check gives **Pass**, the Conductor moves the Card to the next Stage.
- When a CheckStep gives **Fail**, the Conductor stops the Check, and the CommandPicker picks the fix Command of that CheckStep.

```mermaid
flowchart TB
  NX[Next Step]
  subgraph CS[ ]
    direction TB
    CH[CheckStep]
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
2. **The merge of an Irreversible Card.** The Conductor does not merge a Card with the `Irreversible` label. The Owner merges it. Only the Owner removes the label.

The Owner moves a Card by a drag, or by a line in the TechLead's chat, such as "move card <n> into Build" or "move card <n> back to Draft". The TechLead then makes the move. The Authorizer ([conductor#72](http://127.0.0.1:3000/dendral/conductor/issues/72)) proves that the line comes from the Owner. No grant approves a Card.

When the Story, the label or a locked file changes after the move, the Conductor writes one comment on the Card. The Card goes on. The Owner stops the Card with a move back to `Draft`.

### DraftToBuild

Moves a Card from `Draft` to `Build`.

| Order | CheckStep | What the Conductor Verifies |
| :--- | :--- | :--- |
| 1 | `MovedIntoBuild` | The Owner moved the Card into the Build column. The move approves the Card ([The Owner's Two Approvals](#the-owners-two-approvals)). |
| 2 | `NoBlockers` | The GitHost lists no open Card that this Card waits on. |
| 3 | `SpecValid` | The Conductor ran syntactic validation on the Card spec, and recorded Pass. |

**File overlap is a warning.** When an Engineer of another Card in Build changed a file that this Card names, the Conductor posts a warning on the Card that names the other Card and the files. The warning never stops the Card.

**Which Card gets an Engineer.** The Engineer limit on the Controls page sets how many Engineers run at one time. A Card in `Build` waits until fewer Engineers than the limit run. Then the Conductor spawns an Engineer for the top Card of the `Build` column that has none. A waiting Card never goes back to `Draft`.

Until the Engineer limit is built, every Card in `Build` gets an Engineer. The CommandPicker picks StartEngineer for each Event of a Card in Build, not a CheckStep: the Conductor starts the Engineer wherever the Walk stops, also when the Card has an open pull request from earlier work. Before the Conductor starts an Engineer, it asks whether one runs on the Card already. So a Card gets one Engineer, also after a restart of the Conductor ([0005](../../docs/decisions/0005-engineer-start.md), [0033](../../docs/decisions/0033-engineer-from-the-build-stage.md)).

**The Building label.** The Conductor adds the `Building` label to a Card when it spawns the Card's Engineer, and removes the label when the Engineer stops. The Stop Command removes it when the Conductor ends the Engineer of a Card in Done or off the Board. The label only shows the Owner which Cards in `Build` have an Engineer. The Conductor never reads the label to decide anything. The `Now:` labels and the `Delay` label show the Owner what a Card is doing ([UI and Operations](ui-and-operations.md#2-displays-and-the-progress-page)); the Conductor never reads them either.

### BuildToReview

Moves a Card from `Build` to `Review`.

| Order | CheckStep | What the Conductor Verifies |
| :--- | :--- | :--- |
| 1 | `NoBlockers` | The GitHost lists no open Card that this Card waits on. |
| 2 | `PullRequestOpen` | The Engineer opened a pull request for the Card. A merged pull request ends the walk before this CheckStep. |
| 3 | `NotDraft` | The Engineer removed `WIP:` from the pull request title. |
| 4 | `CommitMatches` | The GitHost reported the check results for the newest commit of the pull request. |
| 5 | `NoConflicts` | The GitHost reports no merge conflict between the pull request and master. |
| 6 | `ReviewNotFailed` | The Conductor's code review did not fail the newest commit while fix tries are left. On a failed review, the Card shows in `Build`, and its fix is a [Fresh Start](#the-fresh-start) that names the review comment. |
| 7 | `EpicTestMatchesFeature` | The Card is of no open Epic of its repo, or the Epic test on its branch holds the Scenarios of the newest Epic Feature. |
| 8 | `RequiredChecksReported` | Every check that master requires reported on the newest commit, or the time "No CI started after" passed since the GitHost Sensor first read the commit. Until then the Card waits. |
| 9 | `CIEnded` | CI ended on the newest commit: the GitHost reports it green or red. While CI runs, or before it starts, no Command fixes it, and the Conductor waits. |
| 10 | `CIGreen` | Every check that master requires reported on the newest commit, and the GitHost reports that every CI check of it passed. Only a status that a CI job wrote is a CI check: a status that a person or a script wrote does not count ([0033](../../docs/decisions/0033-engineer-from-the-build-stage.md)). The Card names each missing check. Its fix is TellEngineer ([Red CI](#red-ci)). |

### ReviewToDone

Moves a Card from `Review` to `Done`.

| Order | CheckStep | What the Conductor Verifies |
| :--- | :--- | :--- |
| 1 | `NoBlockers` | The GitHost lists no open Card that this Card waits on. |
| 2 | `NotHeld` | The Card is not held: the Owner, or the TechLead on the Owner's word, set no block until a time that has not come yet. A held Card waits and gets no auto-merge. |
| 3 | `PullRequestOpen` | The Card has an open pull request. A merged pull request ends the walk before this CheckStep. |
| 4 | `CommitMatches` | The GitHost reported the check results for the newest commit of the pull request. |
| 5 | `MasterCurrent` | The GitHost reports that the branch has the newest master. When the branch is behind, the Conductor updates it. |
| 6 | `NoShortcuts` | The Engineer removed every shortcut tag that the Card fixes. |
| 7 | `RequiredChecksReported` | Every check that master requires reported on the newest commit, or the time "No CI started after" passed. Until then the Card waits. |
| 8 | `CIGreen` | Every check that master requires reported on the newest commit, and the GitHost reports that every CI check of it passed, the smoke test of the build included. |
| 9 | `CodeReviewPassed` | The Conductor's code review passed the newest commit against the Card's requirements and the guides. Its fix runs the review, once for each commit. Its Iteration budget is 2 fix tries: when the third review still blocks, no Command fixes it, and the Card waits in `Review` for the Owner ([Validation and Review](validation-and-review.md#5-code-review)). |
| 10 | `Reversible` | The Card has no `Irreversible` label, or the Owner merged its pull request ([The Owner's Two Approvals](#the-owners-two-approvals)). |

`Reversible` waits on the Owner, so it comes last. The Owner merges only when no other CheckStep can change the code.

When the Engineer pushes a new commit to a pull request in `Review`, or its CI fails, a `BuildToReview` CheckStep gives Fail. The Conductor then shows the Card in `Build` until that CheckStep passes again.

### Epic done

> An Epic is a Card that the Conductor does not move through the Stages. The Epic states its goal as a Feature, and
> the Scenarios of that Feature are its definition of done. When a Card of the Epic merges, the Conductor reads the
> Epic's Feature, and when every Scenario passes, the Conductor closes the Epic.

The Feature is the `gherkin` fence under the Epic card's `### Epic` heading; syntactic validation fails each Card of
an Epic whose Feature is not well formed. Every Engineer of a Card of the Epic gets the Feature in its first
instructions. Its Scenarios run as the Epic test, a Gap test until every Scenario passes. The first Card of the Epic
writes the Epic test, and the next Card to reach `EpicTestMatchesFeature` after the Feature changed updates it. When a
Card of the Epic merges and the Epic test on the merge commit matches the newest Feature and carries no `:gap` tag,
the CommandPicker picks `close_epic`, which closes the Epic with one comment that names the merge.

---

## 4. Fixes, Iteration Budgets and Escalation

When a CheckStep gives `Fail`, the CommandPicker picks its fix. A fix is one of these:

- **A wait:** no Command, and no "fix tried" marker. The Conductor waits for an Actor in the OutsideWorld, for example for the GitHost to finish CI.
- **A Command:** for example, a Command starts an Engineer, updates a branch from master, or runs the code review.
- **An act by a Role:** a Role does the fix, for example the TechLead fixes a Card spec that failed validation. The [TechLead's to-do list](ui-and-operations.md#2-displays-and-the-progress-page) shows the task.

Each CheckStep module names its **Iteration budget**: the number of fix tries it allows.

1. When a CheckStep fails, the CommandPicker picks two Commands: the fix, and the MarkerWriter, which writes "fix tried" on the Card.
2. The MarkerReader of the GitHost Sensor reads the Card, and passes that Fact on to the StateKeeper.
3. The try count is the number of "fix tried" markers since the CheckStep last passed. The StateKeeper counts them from the Card, so a restart gives the same count.
4. The StateKeeper calls the CheckStep again with the count. The CheckStep gives Pass, Fail with tries left, or Out of budget.
5. On Out of budget, the CommandPicker picks **Escalate**: it asks the Owner for help and waits for the answer.

```mermaid
flowchart TB
  CH[CheckStep]
  P{Pass}
  F{Fail}
  OB{Out of budget}
  FX[CommandPicker picks the fix and the MarkerWriter]
  SEN[Sensor reads the Card]
  SK[(StateKeeper)]
  ESC[CommandPicker picks Escalate]
  NX[Next Step]

  CH-->P
  CH-->F
  CH-->OB
  F-->FX
  FX-.->SEN
  SEN-->SK
  SK-->|calls again|CH
  OB-->ESC
  P-->NX
```

### Red CI

When CI ends red on a commit of a Card's pull request, the Conductor tells the Card's Engineer once, so the Card never waits for a human to notice:

1. While CI runs, the Walk stops at `CIEnded`. It has no fix, so the CommandPicker picks no Command, and the Conductor waits.
   A cancelled job is no result while a newer job goes on: the GitHost Adapter then reports CI as `pending` ([ADR 0032](../../docs/decisions/0032-cancelled-ci-run-is-no-result.md)).
2. When CI ends red (`failure` or `error`), the Walk stops at `CIGreen`. Its fix is **TellEngineer**, and its fingerprint is the newest commit. ObanUniqueJob keeps one TellEngineer for each Card and commit, however many Walks pick it.
3. The Engineer Adapter types a prompt into the Engineer's session. The prompt names the red commit, and tells the Engineer to read the failed checks, fix the cause and push. It tells the Engineer to skip the prompt when it pushed a newer commit already. The Adapter does not stop the Engineer's turn and does not clear its session, so a busy Engineer reads the prompt after its turn.
4. A push starts CI on the new commit, so the Walk stops at `CIEnded` again, with no extra rule.
5. The CommandPicker picks TellEngineer only while CI failed on fewer than two commits. From the second red commit, the Fresh Start replaces it, so the Engineer never gets both for one Event.

### The Fresh Start

When CI fails on one commit of a Card's pull request, the Engineer fixes it, as [Red CI](#red-ci) says. When CI fails on a second commit of the same pull request, the Engineer gets a Fresh Start from the full context:

1. The StateKeeper records the `FailedCommits` of each Card from its pull request: each commit on which CI failed, once, however many times the GitHost Sensor reads the failure.
2. When CI fails on a new commit, the StateKeeper publishes a `CardChanged` Event with the failed commits, also when the Walk does not change.
3. When the Card is in Build and CI failed on two or more commits, the CommandPicker picks the **Fresh Start**. Its fingerprint names the newest failed commit, so the Engineer gets one Fresh Start for each failed commit after the first.
4. The Engineer Adapter stops the Engineer's turn, clears its session and gives it its first prompt again. The first prompt tells the Engineer to read AGENTS.md first, then the Card in full: its story, its scenarios and its Definition of Done. Only then does the Engineer look at the code. Its branch and pull request may hold earlier work. The Engineer judges that work against the Card: it keeps what serves the Card and changes what does not.

A failed code review also gives the Engineer a Fresh Start, once for each failed review: the first prompt comes with a second prompt that names the review comment ([Validation and Review](validation-and-review.md#5-code-review)). That Fresh Start replaces the Fresh Start of red CI for the same Event.

The Fresh Start is not an Iteration budget. The StateKeeper counts failed commits, not fix tries. The CommandPicker never picks Escalate. What happens at a third failure is a later Card ([ADR 0015](../../docs/decisions/0015-fresh-start.md)).

### The end of an Engineer

When the work of a Card ends, the Conductor ends its Engineer, so the Owner's Sidebar shows only the Engineers of Cards that are not done:

1. The work of a Card ends when its Walk gives `Done`, or when the Owner takes the Card off the Board. The StateKeeper then publishes a `WorkEnded` Event. It publishes it again when the Engineers Sensor first finds the Card's Engineer running, as after a restart of the Conductor.
2. When the Engineer runs, the CommandPicker picks the **Stop Command**. Its fingerprint is the Card, so ObanUniqueJob ends each Engineer once.
3. For a Card off the Board, the EventBus first cancels the queued Commands of the Card, so no other Command runs for it.
4. The Engineer Adapter types `/exit` into the Engineer's session, so the AI Coding Tool quits and the Engineer leaves the Sidebar. It ends the session only when the tool does not quit in time. Then it removes the Card's clone, unless the clone holds work that is not pushed ([decision](../../docs/decisions/20261204162842-engineer-ends-with-its-work.md)).

### Run a CheckStep at Will

A checkstep can fail for many reasons. So at any time, the Owner and the TechLead can re-trigger any CheckStep.

So the tech lead knows these commands are available, a list of Checkstep Commands loads at the start of every TechLead session.

---

## 5. Append-Only Marker Comments and Board Sync

The Conductor stores the history of each Card on its GitHost issue:

- **Append-only comments:** The Conductor writes validation results, design review answers, change reports and merge records as HTML marker comments (`<!-- <kind> <field>=<value> -->`). The Conductor never edits an existing comment.
- **The same Stage after each restart:** The GitHost Sensor turns these comments into Facts. After a restart, the StateKeeper reads the same Facts and calculates the same Stage.
- **Board sync:** The Board is one project on the GitHost. The Conductor acts only on the Cards of its Board, so it never touches a Card of another board. The Board has one column for each Stage. The Owner starts a Card by moving it from `Draft` to `Build` on the Board. The Owner withdraws a Card by moving it back to `Draft`. The Conductor moves a Card back to `Draft` when it reaches a budget. When the Owner withdraws a Card, the Conductor stops the Engineer, and commits and pushes its unpushed work to the Card branch. Then the Conductor deletes the Linux user of the Card, with its home, its clone and its session. The push comes first, because the push is reversible and the delete is not. For every other column change, the Conductor moves the Card on the Board to the column of the Stage that the StateKeeper calculated. This move goes forward only, never back.

---

## 6. Under the Hood

Developers who work on the codebase find these components in `lib/` and `priv/`:

- **Rule definitions:** Each CheckStep is a module in `lifecycle/check_steps/` with its rule, its fix Command and its Iteration budget. Each Transition is a module in `lifecycle/transitions/` that lists the CheckSteps of its Check. Each Stage is a module in `lifecycle/stages/`. `Conductor.Config.Rules` loads and validates them.
- **Stage walk:** `Conductor.Runtime.StateKeeper` runs the Check of each Transition in order, and gives the Card's Stage.
- **Checks:** `Conductor.Runtime.StateKeeper` calls the CheckSteps of one Check in order, and stops at the first Fail. The CommandPicker picks that CheckStep's fix. The StateKeeper reuses a saved result while its fingerprint stays the same ([Signal Loop and State](loop-and-state.md#5-events-decisions-and-commands)).
- **Fingerprints:** `Conductor.Core.Fingerprinter` builds the fingerprint of every CheckStep from the Facts it reads.
- **Iteration budgets:** `Conductor.Runtime.StateKeeper` counts the "fix tried" markers of each CheckStep since it last passed. The CheckStep gives Out of budget when no try is left.
- **Marker comments:** `Conductor.Inputs.Sensors.GitHost.MarkerReader` reads the marker comments, and `Conductor.Commands.MarkerWriter` posts them.
- **Board sync:** `Harness.Commands.BoardColumnMatcher` moves each Card to the Board column of its calculated Stage.