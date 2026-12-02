# Validation and Review

## 1. Purpose and Goals

This document explains how Conductor validates the requirements of a Card before an Engineer starts coding. It also explains how Conductor reviews the code before Conductor merges a pull request.

This design moves three goals forward:

- **Velocity.** Conductor runs fast rule checks first. Conductor stops a bad Card before an Engineer spends tokens on code.
- **Reliability.** Conductor reviews the code against validated requirements. Conductor holds the merge while shortcut tags remain.
- **Reproducibility.** The Fingerprinter hashes every Fact that a CheckStep reads. Conductor gets the same result from the same Facts.

---

## 2. Card Validation

Before an Engineer builds a Card, Conductor validates the **Card spec**. The Card spec is the title, body, decision comments, and linked epic goals of the Card. Conductor runs two validations in order, from cheapest to most expensive:

1. **Syntactic validation.** Conductor runs plain code rules. Conductor checks the required sections, epic links, and Gherkin story syntax. When Conductor records **Fail**, Conductor stops there.
2. **Semantic validation.** Conductor gives the Card spec to the AI Coding Tool in an empty folder. The Card spec is the only input. Conductor looks for two problems:
   - **Contradictions:** two statements in the Card that cannot both be true. Conductor counts different words for the same concept, added detail, and defined terms as valid.
   - **Gaps:** a story scenario with a missing Definition of Done item, or an Owner decision (`<!-- owner-decision -->`) that the TechLead has not added to the Card text.

### How Conductor Uses Validation Results

- **Conductor blocks on syntactic validation.** Conductor records Pass for the `SpecValid` CheckStep of [`DraftToBuild`](card-lifecycle.md#drafttobuild) when Conductor records Pass for syntactic validation.
- **Conductor warns on semantic validation.** When Conductor records Fail for semantic validation, Conductor posts the findings as a comment for the TechLead. Conductor then runs the next CheckStep.
- **Conductor sends failures to the TechLead.** When Conductor records Fail for a Card in `Draft`, `Build`, or `Review`, the [TechLead's to-do list](ui-and-operations.md#2-displays-and-the-progress-page) shows the Card as an Item.
- **Conductor validates each edit before Conductor saves the edit.** The TechLead updates the Card text with the `edit-card` Command. Conductor validates the draft, and reminds the TechLead to update the whole Card the same way. The TechLead saves an edit with no grant from the Owner. When the TechLead edits the Story after the Owner's move into Build, Conductor writes the change on the Card for the Owner, and the Card goes on ([The Owner's Two Approvals](card-lifecycle.md#the-owners-two-approvals)).

---

## 3. Fingerprints and Saved Results

Conductor saves the result of each validation and review. Conductor uses a saved result again while its Facts stay the same:

1. The Fingerprinter builds the fingerprint of a CheckStep from every Fact that the CheckStep reads.
2. The Fingerprinter builds the key as [Modules](modules.md#5-conductorcore-libconductorcore) says (`v1:<hex>`).
3. For Card validation, Conductor uses three Facts: the Card spec, the `SpecValid` CheckStep module, and the model name of the AI Coding Tool.

Conductor writes each result as a marker comment ([Card Lifecycle](card-lifecycle.md#5-append-only-marker-comments-and-board-sync)), with the key in its `inputs=` field. While the key stays the same, the StateKeeper reuses the saved result ([Signal Loop and State](loop-and-state.md#5-events-decisions-and-commands)), so the CommandPicker picks no Command that calls the AI Coding Tool.

For each semantic validation, Conductor saves a full run record: the inputs, the instructions, the response, and the findings. When Conductor records a different result for the same text, the TechLead compares or replays the runs with CLI tools.

---

## 4. Design Review

**Purpose.** The `TechLead` and `Engineer` use design review to build a strong design before writing code. The reviewer acts like a senior `Engineer` and gives helpful advice. The reviewer does not act as a gatekeeper.

**The bar.** Write a design that follows the industry standard and the language's idioms. Make the code simple, clear, easy to change, and easy to test. The reviewer approves a design that scores 8 out of 10 or higher, even when small flaws remain.

**How reviewers tag each finding.** The reviewer gives each finding two tags:
- **Severity:** Mark a bug, a conflict, or a major edge case as `blocking`. Mark all other findings as `advice`. The review passes when no finding has `blocking`.
- **Origin:** Mark a finding as `design` when it improves the target design. Mark a finding as `completeness` when a caller, a reader, or an edge case is missing. Mark a finding as `self-made` when the last edit caused the issue.

**How to answer a review.**
1. Read the code and the `Card`. Improve the design instead of making quick patches just to pass the review.
2. Post your reply in a decisions comment. A decisions comment does not start a new review.
3. Edit the `Card` text only to rewrite a section from the target design.

**How to keep the loop healthy.** Watch for fewer `self-made` findings in each round. When a round has mostly `self-made` findings, stop patching. Rewrite the section once from the target design, or send the remaining choices to the `Engineer` as decisions.

---

## 5. Code Review

When Conductor moves a Card into `Review` and GitHost reports Pass for every CI check, Conductor runs a code review:

1. **Conductor trusts the Card spec.** Conductor takes the validated Card spec as true, and reviews the diff of the pull request.
2. **Conductor keys each code review on its Facts.** The Fingerprinter builds the fingerprint of each code review from every Fact it reads: the newest commit, the requirements of the Card, and the decisions of the Owner. When any other Fact changes, Conductor keeps the saved result.
3. **Conductor returns a failed Card to Build.** When Conductor records Fail for the code review, Conductor posts each finding for the Engineer. Conductor then records Fail for the `ReviewNotFailed` CheckStep, and shows the Card in `Build`.
4. **Conductor limits the tries with the Iteration budget.** Each failed code review counts as one fix try of the `CodeReviewPassed` CheckStep ([Card Lifecycle](card-lifecycle.md#4-fixes-iteration-budgets-and-escalation)).
5. **Conductor writes two kinds of row in a review.** The module of each review `CheckStep` states which rows Conductor writes: Pass/Fail rows, Score rows, or both.
   - **Pass/Fail row:** Conductor checks one requirement: a Definition of Done item, a scenario, or the design. Conductor records `Pass` or `Fail`.
   - **Score row:** Conductor rates the work from 1 to 10. Conductor always writes the reason for the Score.
   - **Threshold:** When the module states a Threshold, Conductor records `Fail` for a Score below the Threshold. When the module states no Threshold, Conductor records `Pass` at any Score.
   - **Code review:** When the Score of a code review is below 8, Conductor also writes how to raise the Score above 8.

   Once a week, Conductor reads every Score row to find code to refactor.

---

## 6. Shortcut Tags

When an Engineer or the TechLead adds a deliberate shortcut, they write a **shortcut tag** in a code comment or a documentation line, in this form: `shortcut: [sc-xxxxxxxx] <ceiling>; the upgrade path is <repo>#<n>`.

- **Format check in CI:** On every commit, GitHost scans tracked files for shortcut tags. GitHost fails the build when a shortcut tag has no valid `sc-` ID or no target Card. GitHost reads only local files for this check and uses no network access.
- **Shortcut fix check:** To fix a shortcut, the TechLead or the Owner writes `Fixes shortcuts: [sc-...] (<repo>)` in the body of the Card that fixes it. The `NoShortcuts` CheckStep of `ReviewToDone` is a Runner. A Command searches the target repo for each listed shortcut tag, and posts the tags it finds on the Card. The CheckStep gives Fail when any listed tag stays in the code.
- **Expand and Contract:** The Expand Card of a breaking change marks its compatibility code with a shortcut tag, and the Contract Card fixes it. See [Changing Code](changing-code.md#when-to-use-two-cards-vs-one-pr).

---

## 7. Testing Rules for AI Steps

GitHost runs the CI tests on the work of Conductor, and on saved outputs of the AI Coding Tool, because the wording of the AI Coding Tool changes on each run. The unit tests check two things:

- The exact instructions that Conductor builds for the AI Coding Tool.
- How Conductor parses and routes saved responses from past runs.

---

## 8. Under the Hood

Developers working on the codebase find these parts in `lib/` and `mix`:

- **Card validators:** `Harness.Card.Validator` runs `Harness.Card.Validator.Syntactic` and `Harness.Card.Validator.Semantic`.
- **Fingerprints:** `Conductor.Core.Fingerprinter` hashes the Facts of each CheckStep with `v1:` SHA-256. `Harness.Card.Validator.RunRecorder` and `RunReplayer` manage run logs (`mix harness.semantic_runs`, `mix harness.semantic_replay`).
- **Draft editing:** `Harness.Commands.EditCard` and `Harness.Card.DraftValidator` validate drafts before saving. `Harness.Card.WritingReminder` stores the whole-card editing rule.
- **Design review and code review:** `Harness.Commands.DesignReviewer` and `Harness.Commands.ReviewAnswerer` manage design reviews. `Harness.Commands.ReviewRunner` and `Harness.Commands.ReviewToDone.Guard.CodeReviewer` manage code reviews.
- **Shortcut tracking:** `Harness.Sensors.ShortcutTagReader`, a part of the GitHost Sensor, and `Conductor.Core.Helpers` validate tags (`mix harness.shortcut_tags`, `mix harness.shortcut_id`).