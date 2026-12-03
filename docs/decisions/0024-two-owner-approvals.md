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
- On Thu 2026-12-03: "This means that I can't tell you to load up a card on the chat. I have to go into the actual
  interface and do the drag. It's inconvenient." The Owner then approved decision 6 as written.
- On the label: "if it's irreversible, it's irreversible. And if it doesn't have the tag, then it's not irreversible
  anymore ... Just keep it simple."

## Decision

1. **The move into Build.** The Owner's move into Build approves the Card as it is now. For a reversible Card, it also
   approves the merge: Conductor merges the Card when its checks pass.
2. **The Owner merges an Irreversible Card.** The CheckStep `Reversible` stops the merge of a Card with the
   `Irreversible` label, in any case, until the Owner merges it. The label that the Card has now decides. Conductor
   never merges a Card whose label it has not read. Only the Owner removes the label, or tells the TechLead to remove
   it (the tool policy, conductor#72).
3. **A change after the move goes on the Card, and the Card goes on.** Conductor keeps a copy of the Card from the
   move. When the Story or the label changes, or the pull request changes a locked file that the Card did not name,
   Conductor writes one comment on the Card. The Owner stops the Card with a move back to Draft, and the next move
   into Build approves the Card again.
4. **The Story is the `gherkin` fence under `### Story`.** An edit of another section is not a change of the Story.
5. **`LockedFilesUnchanged` is not a CheckStep.** The Owner said it "shouldn't stop the card". A changed locked file is
   a change of decision 3.
6. **The Owner's move into Build approves a Card.** The Owner drags the Card, or writes "move card <n> into Build" in
   the TechLead's chat, and the TechLead makes the move. The Owner's line is the approval. No other grant approves a
   Card. The grants for an urgent edit of a Card and for a CheckStep rerun go. A grant only lifts a refusal of the tool
   policy ([0020](0020-tool-policy.md)).
7. **The CommandPicker's laws stay as they are.** A second function, `CommandPicker.report/1`, picks the comment of a
   change, so `pick/2` and its proven laws ([0023](0023-commandpicker-laws-with-lynx.md)) do not change.
8. **Credo's `ModuleDependencies` leaves out `lib/conductor/commands.ex`.** The file only lists the Commands, as the 4
   modules of [0006](0006-code-simple-checks.md) only connect parts of the app.

Rejected:

- **A change stops the Card and waits on the Owner.** The Owner's first text of the Card said this. The newer scenario
  of the Card, after the Owner's approval, says the Card goes on: the rule of conductor#49.
- **`Reversible` and `LockedFilesUnchanged` as CheckSteps that fail on a change, with a comment as the fix.** A fail
  stops the walk, so the Card would not go on, and the CheckStep would need a Fact that the comment was written.
- **`report_change` inside `pick/2`.** One Event could then give more than three Commands. That breaks the law "at
  most three Commands, and no two of the same kind", whose text the Owner chose.

## Consequences

- The Owner approves a Card by the move into Build, and merges an Irreversible Card. Conductor asks for nothing else.
- Conductor merges each green, reversible Card in production. Before, the merge was off.
- The GitHost Sensor reads two more pages for each Card: the issue, and the files of its pull request.
- The Board Sensor reads no Card in Draft, so a Card that comes back to Build keeps its first approval until
  conductor#98.
- One list of locked files serves every repo until conductor#99.
