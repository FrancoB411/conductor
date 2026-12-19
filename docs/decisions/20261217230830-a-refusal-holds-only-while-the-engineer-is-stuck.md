# A Guard Refusal Stops a Card Only While the Engineer Is Stuck on It

**Status:** accepted. The Owner chose the design in the TechLead chat, and the TechLead filed
[card 512: Conductor reads a guard refusal from the Engineer's newest hooks, so a Card is never stopped by a refusal that the Engineer moved past](https://git.dendral.net/dendral/conductor/issues/512).
This record replaces item 5 of [A guard refusal is a Wait](20261205191436-a-guard-refusal-is-a-wait.md). Items 1 to 3
of that record stay. Item 4 goes: Conductor keeps no record of a refusal, so it needs no commit to find a repeat.

## Context

On 2026-12-17 dendral-dashboard#247 showed "refused by the AI Coding Tool's guard" for more than 3 hours, and the Owner
got a Delay for it. The guard had refused only a timer. Then the code review sent the Card back, the Engineer pushed a
commit, and Gitea started no CI on it. Conductor saved each refusal in the `refusals` table, and only a prompt of a
person or a `tell_engineer` that was done ended it. The refusal Rule ranks above every CI Rule, so the Card hid
"No CI started on commit ... in time", and the TechLead found it by hand.

## Decision

1. **The refusal is one of the Engineer's hooks.** The `PermissionDenied` route records the refusal as an
   `EngineerHook` Fact, with its sequence number like every other hook. The Engineer's state keeps the refused call.
2. **The Engineer is stuck on a refusal only while the refusal is its newest hook, or while it waits after the end of
   the turn right after the refusal.** An idle notice of Claude Code after that end keeps it stuck. Each other later
   hook moves past the refusal, and the state drops it (`Conductor.Core.Stops.Known.stuck/2`). The Stop of the
   refusal ends at the next Clock Fact, ended by the Engineer, and the Card's state comes from the current Facts.
3. **A law of the Stops, proven in Lean, keeps it:** "No Card is stopped by a refusal that the Engineer moved past."
4. **No code reads or writes the `refusals` table, and the state of the session keeps the refusal.** A new column of
   `session_states`, `refused`, holds it, so a restart keeps it. The table `refusals` and the column `prompted_at`
   stay for the old copy of a blue and green deploy, and a Contract Card drops them.

Rejected: keep the `refusals` table and end a refusal at the Engineer's next hook. Two records of the Engineer's state
can disagree, as the table and the hooks did on dendral-dashboard#247. Rejected: end a refusal after a timer. A timer
guesses, and the Card would show a false state until it runs out. Rejected, as item 5 of the old record did: keep the
Wait while the Engineer works on, as the Engineer may drop the named deliverable. The code review still fails an
Engineer that drops part of the Card, since it checks the diff against each scenario and each line of the Definition
of Done.

## Consequences

- A Card whose Engineer works on after a refusal shows its true state at once, such as "No CI started on commit ... in
  time".
- A refusal that the Engineer gets around by itself gives at most a short `guard-refused` Stop, which shows nothing
  under 2 minutes.
- No person answers a refusal any more. An Engineer that ends its turn on a refusal stays stopped until a prompt moves
  it on.
- The Stop of a refusal ends at the Clock Fact after the hook that moved past it, not at the time of that hook. The
  Clock sends one each second.
