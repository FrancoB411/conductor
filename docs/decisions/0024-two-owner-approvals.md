# 0024: The Owner Approves a Card in Two Places Only: the Move Into Build and the Merge

**Date:** Wed 2026-12-02

**Status:** accepted. The Owner approved conductor#84 ("84 ok").

## Context

Conductor asked the Owner again for decisions that the Owner had made. Dendral-Platform#721 waited on a start approval,
then on a grant to edit its Story. The guides asked the Owner to approve commits and CheckStep reruns.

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
- "This means that I can't tell you to load up a card on the chat. I have to go into the actual interface and do the
  drag. It's inconvenient."
- "if it's irreversible, it's irreversible. And if it doesn't have the tag, then it's not irreversible anymore ...
  Just keep it simple."
- "yes. Very important. that goes in line with our goals of velocity and reliability. If we are pushing something and
  realize it's wrong, i want to be able to tell you to stop it when I'm on my phone."

## Decision

1. **The Owner moves a Card by a drag or by a line in the chat.** The Owner drags the Card, or writes the move in the
   TechLead's chat, for example "move card <n> into Build" or "move card <n> back to Draft". The TechLead then makes
   the move. Each rule below applies to both ways.
2. **The move into Build.** The Owner's move into Build approves the Card as it is now. For a reversible Card, it also
   approves the merge: Conductor merges the Card when its checks pass. No grant approves a Card.
3. **The Owner merges an Irreversible Card.** The label that the Card has now decides. Only the Owner removes it.
4. **A change after the move does not stop the Card.** Conductor writes one comment on the Card. The Owner stops the
   Card with a move back to Draft.
5. **`CommandPicker.pick/2` and its laws do not change.** A second function picks the comment
   ([0023](0023-commandpicker-laws-with-lynx.md)).
6. **Credo's `ModuleDependencies` leaves out `lib/conductor/commands.ex`.** The file only lists the Commands.

Rejected:

- **A change stops the Card.** The Owner said that the Card goes on.
- **The comment inside `pick/2`.** It breaks the law "at most three Commands".

## Consequences

- Conductor merges each green, reversible Card. Before, the merge was off.
- Until conductor#98, a Card that comes back from Draft keeps its first approval.
- Until conductor#99, one list of locked files serves every repo.
