# A Refusal by the AI Coding Tool's Own Guard of a Call That the Card Names Is a Wait for the TechLead

**Status:** accepted. The Owner approved the design in
[card 222: A refusal by the AI Coding Tool's own guard of a command that the Card names becomes a Wait for the TechLead, so it never stops the Card in silence](https://git.dendral.net/dendral/conductor/issues/222)
(item 1). The Engineer of card 222 chose items 2 to 5, against the alternatives below. The Owner checks them at the
pull request review.

## Context

Claude Code's auto mode classifier refused a command that a Card named: `mix deps.get` for a package of the Card's
plan. The Card stopped, and no Role was told. The classifier belongs to Claude Code, not to Conductor's tool policy,
so no deny rule, grant or setting of Conductor lifts its refusal. The rule of card 49 says: stop a Card only for a
person's decision, and say that decision.

## Decision

1. **A refusal by the guard of a call that the Card names is a Wait for the TechLead.** It has the Cause
   `guard-refused`, and its text quotes the refused call, the guard's reason and the Card's line.
2. **The hook is `PermissionDenied`.** Claude Code runs it after its auto mode classifier refuses a call, with the
   tool, its input and the reason. The Card named `PostToolUse` and `Notification`: Claude Code's docs say that neither
   fires for such a refusal. The hook prints nothing, so the refusal stands; it never asks Claude Code to retry.
3. **The Card's line is the line with the most words of the call.** The words are those of the command but its
   program and its flags, and those of the Engineer's description of the call that look like a name. A call that no
   line names gives no Wait. The alternative, a Wait for every refusal, would put each refusal that the Engineer gets
   around by itself on the TechLead's list, and each one would become a Delay for the Owner after 30 minutes.
4. **The commit is the newest commit of the Card's pull request, or empty before it has one.** The same call on one
   commit gives one Wait. The alternative, the HEAD of the Engineer's clone, needs a new call of the Engineer Adapter
   for each refusal.
5. **A prompt of the TechLead or of the Owner ends the Wait, and a prompt of Conductor does not.** The Wait holds while
   the Engineer works on: the Engineer may drop the named deliverable, and only a person decides that. The refusal
   has a table of its own, `refusals`, with the time of the prompt that answered it, so an answer holds after the
   Engineer's state line moves on. A RollBack starts the old code on the database, and the old code cannot read a key
   of `card_states` that it does not know.

## Consequences

- A refused call that the Card names never stops a Card in silence: the TechLead sees it on the to-do list, and the
  Owner gets a Delay when the TechLead does not answer in 30 minutes.
- A call that names no word of the Card gives no Wait. `mix deps.get` names no package: it gives a Wait only when the
  Engineer's description of the call, or the Card, names a word of it, such as `deps.get` or the package.
- Conductor reads the answer from the Engineer's state line at each Poller pass. A prompt whose turn ends before the
  next pass leaves no trace in the line, so the Wait holds until the next prompt of a person. Card 121, the
  EngineerState Sensor, reads every hook through the API and closes that gap.
