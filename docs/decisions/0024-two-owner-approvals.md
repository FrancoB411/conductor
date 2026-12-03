# 0024: The Owner Approves a Card in Two Places Only: the Move Into Build and the Merge

**Date:** Wed 2026-12-02

**Status:** accepted. The TechLead wrote conductor#84 on the Owner's words, and the Owner approved it ("84 ok").

## Context

On Wed 2026-12-02, Conductor and the harness asked the Owner again for decisions that the Owner had made.
Dendral-Platform#721 waited on a separate start approval, and then on a 30-minute grant to change its Story.
conductor#64's text held its own step "the Owner approves the laws". The guides held three more approvals: `Reversible`
and `LockedFilesUnchanged` asked the Owner to approve the newest commit, and a rerun of a CheckStep by the TechLead
needed the Owner's grant.

The Owner:

- "the move from ready to build is a bug because I was not properly notified that I needed to physically drag it, and
  also I should not have had to say go. That should be implicit in the drag."
- "This should simplify. We should not get new rules. We should remove rules ... We have a design. The design
  incorporates this."
- "the card, when it goes into build, is already tagged reversible or irreversible. So if I move it, I have to know
  that it's an irreversible card when I move it into build. But once I move it into build, unless something changes
  ... it's already approved. And the same thing with locked files unchanged ... it shouldn't stop the card. I should
  stop the card if I want to ... What cannot happen is that I approve it and then it becomes irreversible, or it
  becomes like locked files changed and I wasn't informed about it."
- "I have two approval steps. One is you drag it into build, and the other one is you merge the pull request."

## Decision

1. **The move into Build approves the Card as it stands.** It approves the Card's text, its `Irreversible` label or
   the lack of it, and the locked files that its text names. For a reversible Card, it approves the merge too: the
   Conductor merges the Card when its checks pass. The config switch `:auto_merge`, which kept the merge off, goes.
2. **The Owner merges an Irreversible Card.** The CheckStep `Reversible` comes before the merge in `ReviewToDone`. It
   passes when the Card has no `Irreversible` label, or when its pull request is merged. It has no fix, so an
   Irreversible Card waits in Review on the Owner's merge. With no label read yet, it fails: Conductor never merges a
   Card whose label it has not read. It reads the label in any case: conductor has `Irreversible`, and the org has
   `irreversible`, which every repo can use. The label that the Card has now decides, not the label at the move. Only
   the Owner removes the label, or tells the TechLead to remove it; the tool policy (conductor#72) enforces that rule.
   The Owner: "if it's irreversible, it's irreversible. And if it doesn't have the tag, then it's not irreversible
   anymore ... Just keep it simple."
3. **A change after the move goes on the Card, and the Card goes on.** The StateKeeper keeps a copy of the Card's
   text and labels from the first read in Build (the `:approved` Fact). `Conductor.Core.Approval` compares the newest
   Card with that copy: a change of the Story, a change of the label, or a locked file that the pull request changes
   and that the Card's text did not name. Each change is one `InputChanged` Event, and the CommandPicker picks one
   `report_change` Command for it, which writes one comment on the Card. The key of the Event holds the time that the
   StateKeeper saw the change, so a change that is undone and done again gives a second comment. The Owner stops the
   Card with a move back to Draft. A `Column` Fact of Draft removes the copy, so the next move into Build approves
   the Card as it then stands.
4. **The Story is the `gherkin` fence under `### Story`.** A tick of the Closing Checklist, or an edit of another
   section, is not a change of the Story. A Card with no Story fence compares its whole text.
5. **`LockedFilesUnchanged` is not a CheckStep.** The Owner said it "shouldn't stop the card", so it has no Fail to
   give. The locked-file comparison is a change report of decision 3. The locked files are `AGENTS.md`, `PHOENIX.md`
   and `engineering-guidelines.md`, the copies of the app template, for every repo of the Board.
6. **The Owner's move into Build approves a Card.** The Owner drags the Card, or writes "move card <n> into Build" in
   the TechLead's chat, and the TechLead makes the move. The Owner's line is the approval. No other grant approves a
   Card. The grant for an urgent edit of a Card and the grant for a CheckStep rerun go. A grant only lifts a refusal
   of the tool policy ([0020](0020-tool-policy.md)). The Owner approved this wording on Thu 2026-12-03, before the
   merge: "This means that I can't tell you to load up a card on the chat. I have to go into the actual interface and
   do the drag. It's inconvenient."
7. **The CommandPicker's laws stay as they are.** `pick/2` takes a `CardChanged` Event, and Lean proves its three laws
   ([0023](0023-commandpicker-laws-with-lynx.md)). The report is a second function, `CommandPicker.report/1`, for the
   `InputChanged` Event. It does not change `pick/2`, its laws or their proofs.

8. **Credo's `ModuleDependencies` leaves out `lib/conductor/commands.ex`.** The file only declares the boundary of the
   Commands and exports each Command, so its job is to name many modules, as the 4 modules of
   [0006](0006-code-simple-checks.md). The sixth Command gave it 11. Boundary's `exports: :all` would keep it at 10, but
   `test/architecture/boundary_options_test.exs` forbids that option, which switches the boundary check off.

Rejected:

- **A change stops the Card and waits on the Owner.** The Owner's first text of the Card said this. The newer scenario
  of the Card, after the Owner's approval, says the Card goes on: the rule of conductor#49.
- **`Reversible` and `LockedFilesUnchanged` as CheckSteps that fail on a change, with a comment as the fix.** A fail
  stops the walk, so the Card would not go on, and the CheckStep would need a Fact that the comment was written.
- **`report_change` inside `pick/2`.** One Event could then give more than three Commands. That breaks the law "at
  most three Commands, and no two of the same kind", whose text the Owner chose.

## Consequences

- The Owner approves a Card once, by the move into Build, and merges an Irreversible Card. Conductor asks for nothing
  else.
- Conductor merges each green, reversible Card in production. Before, the merge was off.
- The GitHost Sensor reads one more page for each Card on each reconcile (the issue), and one more for a Card with a
  pull request (its files).
- A Card that the Owner moves back to Draft and then into Build again keeps its first approval in production: the
  Board Sensor reads no Card in Draft, so no `Column` Fact of Draft comes. `Conductor.Core.Approval` tags this as a
  shortcut. The withdraw to Draft is conductor#98.
- One list of locked files serves every repo of the Board, with a shortcut tag in `Conductor.Core.Approval`. A repo
  that locks other files needs a list for each repo in config (conductor#99).
