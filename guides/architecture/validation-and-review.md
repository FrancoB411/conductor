# Validation and Review

## 1. Purpose and Goals

> "Once I've nominated a card, unless a change is necessary because it fails some sort of major validation, nomination is a yes, unless something is required to change." (the Owner, 2026-11-12)

This document explains how Conductor validates the requirements of a Card before an Engineer starts coding. It also explains how Conductor reviews the code before Conductor merges a pull request.

This design moves three goals forward:

- **Speed.** Conductor runs fast rule checks first. Conductor stops a bad Card before an Engineer spends tokens on code.
- **Reliability.** Conductor reviews the code against validated requirements. Conductor holds the merge while shortcut tags remain.
- **Reproducibility.** The Fingerprinter hashes every Fact that a Check reads. Conductor gets the same result from the same Facts.

The [decision log](../../docs/decisions/README.md) holds why each rule of this guide is as it is.

---

## 2. Card Validation

Before an Engineer builds a Card, Conductor validates the **Card spec**: the text of the Card. The `SpecValid` Check of [`DraftToBuild`](card-lifecycle.md#drafttobuild) runs plain code rules ([conductor#199](https://git.dendral.net/dendral/conductor/issues/199)):

1. **The required sections.** The Card has each section that the [card-writing guide](https://git.dendral.net/dendral/guides/src/branch/master/card-writing-guide.md) requires and that Conductor's Cards hold: `### Now We Can` (or `### What It Removes`), `### Why It Matters`, `### Story`, `### Success Criteria`, `### Audit`, `### Enforced Rules`, `### Implementation Plan` and the section of what is out of scope.
2. **A well-formed Story.** The Story holds a `gherkin` code block. Gherkin, the parser of the feature tests, reads it. The Story has a `Feature:` line and a Scenario, and each Scenario has a Given, a When and a Then step.
3. **The Reuse answers.** A Card names its Reuse answers before an Engineer starts: its `### Audit` holds a line that starts with `Reuse:`, such as `- **Reuse:** None: ...`. A line in a code fence does not count. `SpecValid` checks only that the answers exist; the code review judges whether they are true ([conductor#500](https://git.dendral.net/dendral/conductor/issues/500)) (kept by `test/conductor/core/card_spec_test.exs`).

### How Conductor Uses Validation Results

- **Conductor refuses a broken Card before the Owner sees it.** The Command `put_in_draft` runs the same rules before it adds a Card to the Board. When the text breaks a rule, Conductor keeps the Card off the Board and writes each broken rule into the Action log. The TechLead fixes the text and sends the Command again ([conductor#433](https://git.dendral.net/dendral/conductor/issues/433)) (kept by `test/conductor/commands/put_in_draft_test.exs`).
- **Conductor blocks on the rules.** When the Card's text breaks a rule, `SpecValid` records Fail. Conductor keeps the Card in `Draft` and starts no Engineer, even after the Owner moves it into Build (kept by `test/conductor/core/card_spec_test.exs`).
- **Conductor sends failures to the TechLead.** Conductor gives the Card a `spec-invalid` Stop whose text names each broken rule. The [TechLead's to-do list](ui-and-operations.md#2-displays-and-the-progress-page) shows it. When the Stop passes its time budget, it becomes a Delay on the Owner's list, so a Card that waits on the TechLead does not wait unseen.
- **The TechLead fixes the text.** No Command fixes the Card. The TechLead edits the Card's text, and the next walk passes the Card.
- **The move into Build approves the Card as it stands.** When its Story changes after the move, Conductor writes the change on the Card for the Owner, and goes on with the Card ([The Owner's Two Approvals](card-lifecycle.md#the-owners-two-approvals)).

Conductor runs no semantic check of the Card spec by the AI Coding Tool. The Owner decided to build the rules only (conductor#199).

---

## 3. Fingerprints and Saved Results

Conductor saves the result of each validation and review. Conductor uses a saved result again while its Facts stay the same:

1. The Fingerprinter builds the fingerprint of a Check from every Fact that the Check reads.
2. The Fingerprinter builds the key as [Modules](modules.md#5-conductorcore-libconductorcore) says (`v1:<hex>`).
3. For Card validation, the fingerprint of `SpecValid` holds the rules that the Card's text breaks and the Card's pull request. The StateKeeper keeps the result.

Conductor writes each result as a marker comment ([Card Lifecycle](card-lifecycle.md#5-append-only-marker-comments-and-board-sync)), with the key in its `inputs=` field. While the key stays the same, the StateKeeper reuses the saved result ([Signal Loop and State](loop-and-state.md#5-events-checks-and-commands)), so the CommandPicker picks no Command that calls the AI Coding Tool.

---

## 4. Design Review

The TechLead reviews the design of each Draft Card by hand, before the Owner moves the Card into Build: [How We Work, "The Design Review"](https://git.dendral.net/dendral/guides/src/branch/master/how-we-work.md#7-the-design-review). Conductor runs no design review.

---

## 5. Code Review

When the Engineer's pull request passes CI, Conductor reviews it against its Card and the guides before it merges. The review advises: the reviewer never edits code, and the Engineer owns every fix. The review is built so that it cannot loop:

1. **Conductor trusts the Card spec.** The reviewer reads the Card, the guide rules of the checklist and the diff, and judges only whether the diff meets them. It does not judge the design of the Card.
2. **One bounded call.** The Reviewer runs one turn with no tools and a time limit. Everything it reads is in its prompt. When the time runs out, `timeout` sends TERM to the call; a call that ignores TERM is ended by KILL after its grace time, and gives a timeout (kept by `test/conductor/adapters/reviewer/claude_code_test.exs`).
   Recorded test answers (`test/cassettes/`) leave the diff before the Reviewer reads it: the Reviewer sees each one as one line with its path and its count of changed lines. Large recorded answers would push the prompt past the Reviewer's input size, and the Card's own tests replay them ([conductor#285](https://git.dendral.net/dendral/conductor/issues/285)). The citation check and the fingerprint read the same diff.
3. **One review for each commit.** Conductor reviews each newest commit once, and never samples a saved result again without a request. A request to [run `CodeReviewPassed` again](card-lifecycle.md#run-a-check-again) reviews the same commit once more ([conductor#322](https://git.dendral.net/dendral/conductor/issues/322)) (kept by `test/features/conductor_322_test.exs`). The marker of the review comment records the fingerprint of its inputs, with no commit, and the digest of the Card text that it read (`spec=`). A review verdict stands for the Card's text and the pull request's own change ([conductor#651](https://git.dendral.net/dendral/conductor/issues/651)):
   - **A pass carries.** The fingerprint holds the Card spec and the pull request's own change: the reviewable diff with no `index` line and no line numbers in a hunk header. It leaves out the `RULE` rows of master. A newest commit with the inputs of a passed review gets that pass again, with no call to the Reviewer ([conductor#590](https://git.dendral.net/dendral/conductor/issues/590)). So an update of the branch from master keeps its pass, even when master changed a `RULE` row or the line numbers of the pull request's files.
   - **A change of the Card reruns a failed review.** When the Card's text changes after a failed review of the newest commit, the walk takes the change as a request to run `CodeReviewPassed` again, keyed with the digest of the new text. Conductor reviews the same commit once more, with no push. A comment on the Card changes no text, so it asks for no review. A review runs at most once for each commit and each Card text, unless a person asks for it ([conductor#707](https://git.dendral.net/dendral/conductor/issues/707)) (kept by `test/conductor/core/lifecycle/review_again_test.exs`). A failed review never carries.
   - **A review runs only when it can change the verdict.** After a pass the blocking set is empty, and a later round can only shrink it (item 6). So a change of master's guides after a pass runs no review. A change of the Card's text after a pass runs none at once; the next commit has a new fingerprint, so its review calls the Reviewer. A `stop` waits for the Owner (item 8). (kept by `test/conductor/commands/review_code_test.exs`)
4. **A closed checklist.** The review writes one row for each Definition of Done line (`DOD n`), one for each scenario (`SCENARIO n`), one for each line of the Card's `### Enforced Rules` (`ENFORCED n`), one for each guide section that holds a `(checked by review: ...)` line (`RULE <guide>#<anchor>`), and one Score row. Conductor reads those sections at master, in dendral/guides first, then in the `guides/` folder of the Card's repo ([conductor#300](https://git.dendral.net/dendral/conductor/issues/300)). Where a rule lives and how it is marked: [dendral/guides README, "How a rule reaches the code review"](https://git.dendral.net/dendral/guides/src/branch/master/README.md#how-a-rule-reaches-the-code-review-and-how-a-level-replaces-it). Conductor drops any other row. There is no design row.
5. **A Fail row blocks only with a citation that verifies.** A plain code check, not the reviewer, verifies each Fail row. Its quote must be in the text of its own checklist row, word for word. It must also name a line of the diff (`file:line`). A `ENFORCED` row names a file instead: a check file that its Card line names and that the diff does not add or change. A Card line that says `checked by review:` names no check file, so its row never blocks. Any other Fail row is advice. Conductor also makes a RULE row from a guide section with a `(rated by review: ...)` line, and the Reviewer answers it as before. A rated row never blocks: its Fail shows as `Rated`, and the marker of the comment records it in `rated=<keys>` ([conductor#643](https://git.dendral.net/dendral/conductor/issues/643)) (kept by `test/conductor/core/code_review_test.exs`).
6. **The blocking set can only shrink.** The same prompt reads the whole checklist in each review. After the first review, a row blocks only when it blocked in the review before, also when both reviews read the same commit. So a later review never adds a blocking row, and the review ends by design. A new fault that breaks a test turns CI red.
7. **A failed review returns the Card to Build.** Conductor records Fail for the `ReviewNotFailed` Check, and the Engineer gets a [Fresh Start](card-lifecycle.md#the-fresh-start) with the Card, the guides and the review comment. The Engineer fixes each blocking row from the whole design, checks the whole Card again and pushes.
8. **Conductor limits the tries.** `CodeReviewPassed` allows 2 fix tries, so at most 3 reviewed commits. Only a push spends a fix try. The round of a review counts the commits that Conductor reviewed. So one more review of the same commit keeps its round ([conductor#707](https://git.dendral.net/dendral/conductor/issues/707)) (kept by `test/conductor/core/code_review_test.exs`). When the review of the third commit still blocks, Conductor does not merge: it keeps the Card in Build until the TechLead decides, with a Stop of the cause `tech-lead-decision` ([conductor#630](https://git.dendral.net/dendral/conductor/issues/630), [conductor#650](https://git.dendral.net/dendral/conductor/issues/650)).

**Each rule has its check, and Conductor stops no Card at a gate.** Each Card names the check that enforces each rule it adds, in its `### Enforced Rules`, and the `SpecValid` Check also requires that section. Conductor helps the Engineer build each check before it blocks ([conductor#260](https://git.dendral.net/dendral/conductor/issues/260)):

- **Conductor tells first.** The Engineer's first prompt lists each line of `### Enforced Rules` as a task, so the Engineer builds each check with the code.
- **The failure names the fix.** A `ENFORCED` row that fails quotes the Card's line and names the missing check file, and the Engineer gets a Fresh Start with the review comment, as for any blocking row.
- **Only the Card that makes a gap fails.** The test `test/architecture/guides_name_existing_checks_test.exs` fails when a guide line names a check file that does not exist. Its message names the guide, the line, the file and the two ways out. Master holds no such gap, so a Card that does not touch the guide or the check never fails on it.
- **The Guide names the Check too.** A Rule that a Card adds to a Guide names the Check that keeps it on the same line (kept by `test/features/conductor_287_test.exs`). The line ends with ``(kept by `<check file>`)`` or `(checked by review: <reason>)`, the same `kept by` as the Card's line. A Card's line names its Rule in double quotes, and a plain code check finds the Guide line that holds that text, at the commit of the pull request. When that Guide line names neither the check file nor `checked by review:`, the check fails the `ENFORCED` row by itself: the row names the Guide line and the exact text to add ([conductor#287](https://git.dendral.net/dendral/conductor/issues/287)). The Reviewer does not judge it, so it cannot loop. The gap check above then covers each such Rule.
- **There is always a way out.** `checked by review:` with a reason is a valid answer, in a Card and in a guide.

**Two kinds of row.** The module of each review `Check` states which rows Conductor writes: Pass/Fail rows, Score rows, or both.

- **Pass/Fail row:** Conductor checks one requirement: a Definition of Done item, a scenario, or a guide rule. Conductor records `Pass` or `Fail`.
- **Score row:** Conductor rates the work from 1 to 10. Conductor always writes the reason for the Score. Below 8, the reason says how to raise the Score to 8.
- **Threshold:** When the module states a Threshold, Conductor records `Fail` for a Score below the Threshold. When the module states no Threshold, Conductor records `Pass` at any Score. The code review states no Threshold: it records its Score, and the Score does not gate the merge.

**The weekly refactor list.** The Score of the code review gates nothing, so Conductor reads every Score row once a week to find code to refactor:

- The GitHost Sensor reads the Score row of each review comment as a Fact, and the StateKeeper records it at the time of the next `Clock` Fact.
- At the first `Clock` Fact of a week, the StateKeeper saves the list of the week before: the 10 lowest Scores, the lowest first, each with its reason and the files of its pull request. The week is the fingerprint of the list, so the list is saved once. A week with no review gives an empty list, and no Command runs.
- The TechLead reads the newest list with the API query `refactor_list`, and proposes refactor Cards from it.

---

## 6. Shortcut Tags

When an Engineer or the TechLead adds a deliberate shortcut, they write a **shortcut tag** in a code comment or a documentation line, in this form: `shortcut: [sc-xxxxxxxx] <ceiling>; the upgrade path is <repo>#<n>`.

- **Format check in CI:** On every pull request, CI runs `scripts/check-shortcut-tags.sh`, which scans the tracked files for shortcut tags. CI fails when a shortcut tag has no valid `sc-` ID, has an ID that another tag already holds, or has no target Card. The check reads only local files and uses no network access.
- **Shortcut fix check:** To fix a shortcut, the TechLead or the Owner writes `Fixes shortcuts: [sc-...] (<repo>)` in the body of the Card that fixes it. The `NoShortcuts` Check of `BuildToReview` waits on outside work, and runs before the code review ([conductor#630](https://git.dendral.net/dendral/conductor/issues/630)). A Command searches the target repo for each listed shortcut tag, and posts the tags it finds on the Card. The Check gives Fail when any listed tag stays in the code.
- **Expand and Contract:** The Expand Card of a breaking change marks its compatibility code with a shortcut tag. The Contract Card fixes that shortcut. See [Changing Code](changing-code.md#when-conductor-needs-two-cards).

---

## 7. Testing Rules for AI Steps

GitHost runs the CI tests on the work of Conductor, and on saved outputs of the AI Coding Tool, because the wording of the AI Coding Tool changes on each run. The unit tests check two things:

- The exact instructions that Conductor builds for the AI Coding Tool.
- How Conductor parses and routes saved responses from past runs.

(checked by review: a test that calls a live AI Coding Tool)
