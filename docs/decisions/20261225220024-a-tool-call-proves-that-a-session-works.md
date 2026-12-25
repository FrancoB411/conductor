# A Tool Call Proves That a Session Works

**Date:** Fri 2026-12-25

**Status:** accepted. The TechLead named the options and picked option A in
[card 764: Conductor sees that an Engineer works at its first tool call, instead of "Engineer did not start" when a Deploy loses its first hook](https://git.dendral.net/dendral/conductor/issues/764),
and the Owner moved the Card into Build. The Read-back of the Card adds item 3.

This record replaces one sentence of item 2 of
[The state of each AI session comes from its hooks](20261207031820-engineer-state-from-hooks.md): a hook of a subagent
"changes no state".

## Context

Only a hook that sets a state proved that a session works, and the first one is the prompt. The hook script waits 2
seconds at most for the API, so a Deploy can lose that hook. No later tool call corrected the state. Two Engineers that
worked got the Stop "Engineer did not start", which asks the TechLead for a restart. A restart loses the work of the
session.

A hook also named only its Card. So a late hook of an older session could now hide a newer Engineer that is really gone.

## Decision

1. **The end of a tool call sets a session with no known state to working.** The state names no sender, because the
   prompt is unknown.
2. **The tool call of a subagent proves it too.** A subagent runs only in a session that works. Each other hook of a
   subagent still changes no state.
3. **The StateKeeper drops each hook of a session that ended less than 10 seconds ago.** It knows the session by the
   `session_id` of Claude Code. The 10 seconds are longer than the 2 seconds that the hook script waits. After them, a
   hook of that id is of a session that goes on, so it counts.

## Alternatives

- **The hook script tries again for longer.** Rejected: each hook then waits during a Deploy, and a hook can still be
  lost.
- **No start of an Engineer during a Deploy.** Rejected: it couples two parts, and a running session can lose a hook
  too.

## Consequences

- One lost prompt hook leaves a wrong state only until the next tool call ends.
- A lost `Stop` hook still leaves an idle Engineer shown as working.
- The ids live in memory only. In the seconds after a restart of Conductor, a late hook of an older session can still
  count.
