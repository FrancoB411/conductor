# A Restart Keeps the Engineer Limit

**Status:** accepted. The TechLead picked option A in
[card 672: The TechLead's restart of a Card whose Engineer does not run waits for a free slot of the Engineer limit, instead of starting an Engineer past the limit](https://git.dendral.net/dendral/conductor/issues/672),
and the Owner approved the Card at its move into Build. This record adds a rule to
[Restart one Engineer](20261205211830-restart-one-engineer.md). The rest of that record stays.

## Context

On 2026-12-21 at 01:05 EST, after the reboot, the TechLead restarted 5 dead Engineers. 7 Engineers then ran at the
Engineer limit of 6. The route of `restart_engineer` asked the Authorizer and kept the Command. It never read the
Engineer limit. Since [card 654](https://git.dendral.net/dendral/conductor/issues/654), the Build queue starts the
Engineer of a Card whose session ended by itself, in its turn. So a restart past the limit is never needed.

## Decision

1. **The Engineer limit bounds every start.** While the limit is full, the API route refuses (409) a restart of a
   Card whose Engineer does not run. The reply names the Card's place in the Build queue, or says that the Card waits
   in no Build queue. The Build queue then starts that Engineer in its turn.
   - Rejected, option B: keep the restart as a job that waits for a free slot. It is a second queue next to the Build
     queue, with its own order and its own bugs.
2. **A restart of a running Engineer runs at a full limit.** It ends one session and starts one, so the count of
   running Engineers does not change.
3. **The route counts the running Engineers as the Build queue does** (`StateKeeper.EngineerQueue.room/3`): the
   newest `Engineers` Fact, and each kept start that it did not see yet. A failed read gives 503, and the route keeps
   no Command.

## Consequences

- The TechLead's restarts after a reboot never run more Engineers than the limit.
- The route checks the limit, and the start runs later, in a job. Two restarts in the same moment, or a restart and a
  pass of the Build queue, can still start one Engineer past the limit, until one Engineer ends. The upgrade path is
  a check of the limit in the start job itself.
