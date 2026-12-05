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

Before an Engineer builds a Card, Conductor validates the **Card spec**. The Card spec is the title, body, decision comments, and linked epic goals of the Card. Conductor runs two validations in order, from cheapest to most expensive:

1. **Syntactic validation.** Conductor runs plain code rules. Conductor checks the required sections, epic links, and Gherkin story syntax. When Conductor records **Fail**, Conductor stops there.
2. **Semantic validation.** Conductor gives the Card spec to the AI Coding Tool in an empty folder. The Card spec is the only input. Conductor looks for two problems:
   - **Contradictions:** two statements in the Card that cannot both be true. Conductor counts different words for the same concept, added detail, and defined terms as valid.
   - **Gaps:** a story scenario with a missing Definition of Done item, or an Owner decision (`<!-- owner-decision -->`) that the TechLead has not added to the Card text.

### How Conductor Uses Validation Results

- **Conductor blocks on syntactic validation.** Conductor records Pass for the `SpecValid` Check of [`DraftToBuild`](card-lifecycle.md#drafttobuild) when Conductor records Pass for syntactic validation.
- **Conductor warns on semantic validation.** When Conductor records Fail for semantic validation, Conductor posts the findings as a comment for the TechLead. Conductor then runs the next Check.
- **Conductor sends failures to the TechLead.** When Conductor records Fail for a Card in `Draft`, `Build`, or `Review`, the [TechLead's to-do list](ui-and-operations.md#2-displays-and-the-progress-page) shows the Card as an Item.
- **Conductor checks each edit before it saves it.** The TechLead edits a Card with the `edit-card` Command. Conductor checks the draft, reminds the TechLead to update the whole Card, and saves it. If the Card is in Build or later, Conductor also writes the change on the Card for the Owner, and the Card goes on ([The Owner's Two Approvals](card-lifecycle.md#the-owners-two-approvals)).

---

## 3. Fingerprints and Saved Results

Conductor saves the result of each validation and review. Conductor uses a saved result again while its Facts stay the same:

1. The Fingerprinter builds the fingerprint of a Check from every Fact that the Check reads.
2. The Fingerprinter builds the key as [Modules](modules.md#5-conductorcore-libconductorcore) says (`v1:<hex>`).
3. For Card validation, Conductor uses three Facts: the Card spec, the `SpecValid` Check module, and the model name of the AI Coding Tool.

Conductor writes each result as a marker comment ([Card Lifecycle](card-lifecycle.md#5-append-only-marker-comments-and-board-sync)), with the key in its `inputs=` field. While the key stays the same, the StateKeeper reuses the saved result ([Signal Loop and State](loop-and-state.md#5-events-checks-and-commands)), so the CommandPicker picks no Command that calls the AI Coding Tool.

For each semantic validation, Conductor saves a full run record: the inputs, the instructions, the response, and the findings. When Conductor records a different result for the same text, the TechLead compares or replays the runs with CLI tools.

---

## 4. Design Review

**Purpose.** The `TechLead` and `Engineer` use design review to build a strong design before writing code. The reviewer acts like a senior `Engineer` and gives helpful advice. The reviewer does not act as a gatekeeper.

**The bar.** Write a design that follows the industry standard and the language's idioms. Make the code simple, clear, easy to change, and easy to test. The reviewer approves a design that scores 8 out of 10 or higher, even when small flaws remain.

**How reviewers tag each finding.** The reviewer gives each finding two tags:
- **Severity:** Mark a bug, a conflict, or a major edge case as `blocking`. Mark all other findings as `advice`. The review passes when no finding has `blocking`.
- **Origin:** Mark a finding as `design` when it improves the design. Mark a finding as `completeness` when a caller, a reader, or an edge case is missing. Mark a finding as `self-made` when the last edit caused the issue.

**How to answer a review.**
1. Read the code and the `Card`. Improve the design instead of making quick patches just to pass the review.
2. Post your reply in a decisions comment. A decisions comment does not start a new review.
3. Edit the `Card` text only to rewrite a section from the design.

**How to keep the loop healthy.** Watch for fewer `self-made` findings in each round. When a round has mostly `self-made` findings, stop patching. Rewrite the section once from the design, or send the remaining choices to the `Engineer` as decisions.

---

## 5. Code Review

When the Engineer's pull request passes CI, Conductor reviews it against its Card and the guides before it merges. The review advises: the reviewer never edits code, and the Engineer owns every fix. The review is built so that it cannot loop:

1. **Conductor trusts the Card spec.** The reviewer reads the Card, the listed guide rules and the diff, and judges only whether the diff meets them. It does not judge the design of the Card.
2. **One bounded call.** The Reviewer runs one turn with no tools and a time limit. Everything it reads is in its prompt.
3. **One review for each commit.** Conductor reviews each newest commit once, and never samples a saved result again. The marker of the review comment records the fingerprint of its inputs: the commit, the Card spec, the commit of each guide, the prompt and the model.
4. **A closed checklist.** The review writes one row for each Definition of Done line (`DOD n`), one for each scenario (`SCENARIO n`), one for each guide rule of a fixed list (`RULE <guide>#<anchor>`), and one Score row. Conductor drops any other row. There is no design row.
5. **A Fail row blocks only with a citation that verifies.** A plain code check, not the reviewer, verifies each Fail row: its quote must be in the text of its own checklist row, word for word, and it must name a line of the diff (`file:line`). Any other Fail row is advice.
6. **The blocking set can only shrink.** The same prompt reads the whole checklist in each round. From round 2 on, a row blocks only when it blocked in the round before. So a later round never adds a blocking row, and the review ends by design. A new fault that breaks a test turns CI red.
7. **A failed review returns the Card to Build.** Conductor records Fail for the `ReviewNotFailed` Check, and the Engineer gets a [Fresh Start](card-lifecycle.md#the-fresh-start) with the Card, the guides and the review comment. The Engineer fixes each blocking row from the whole design, checks the whole Card again and pushes.
8. **Conductor limits the tries.** `CodeReviewPassed` allows 2 fix tries, so at most 3 reviews. When the third review still blocks, Conductor does not merge: the Card waits in Review for the Owner, with a Stop of the cause `owner-decision`.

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

- **Format check in CI:** On every pull request, CI runs `scripts/check-shortcut-tags.sh`, which scans the tracked files for shortcut tags. CI fails when a shortcut tag has no valid `sc-` ID or no target Card. The check reads only local files and uses no network access.
- **Shortcut fix check:** To fix a shortcut, the TechLead or the Owner writes `Fixes shortcuts: [sc-...] (<repo>)` in the body of the Card that fixes it. The `NoShortcuts` Check of `ReviewToDone` waits on outside work. A Command searches the target repo for each listed shortcut tag, and posts the tags it finds on the Card. The Check gives Fail when any listed tag stays in the code.
- **Expand and Contract:** The Expand Card of a breaking change marks its compatibility code with a shortcut tag. The Contract Card fixes that shortcut. See [Changing Code](changing-code.md#when-conductor-needs-two-cards).

---

## 7. Testing Rules for AI Steps

GitHost runs the CI tests on the work of Conductor, and on saved outputs of the AI Coding Tool, because the wording of the AI Coding Tool changes on each run. The unit tests check two things:

- The exact instructions that Conductor builds for the AI Coding Tool.
- How Conductor parses and routes saved responses from past runs.
