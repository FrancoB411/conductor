# The Front Door Follows the Lock

**Status:** accepted. The TechLead wrote this design in the Implementation Plan of
[card 132: Conductor answers at one fixed address on port 4010, whichever copy works now (the front door)](https://git.dendral.net/dendral/conductor/issues/132)
(2026-12-06). It replaces the line "No front door exists on port 4010" of
[0034](0034-tool-policy-build.md).

## Context

Blue answers on port 4011 and Green on port 4012 ([0028](0028-blue-green-deploy.md)), and nothing answered on port
4010. So each caller had to know both ports and try them in turn. The hook of each session tried Blue first, and waited
longer when Blue was the stopped copy. The Owner had no command that named the copy that works.

## Decision

1. **The front door is a second listener of the Endpoint, in the work of the copy.** The copy that takes the lock
   starts its work, and the work holds a `Bandit` listener of `ConductorWeb.Endpoint` on `127.0.0.1:4010`
   (`front_door` of the Deploy config). The hand-over stops the work before the copy lets go of the lock. So only the
   copy that holds the lock answers on port 4010. No new process watches the lock, and nothing runs repeatedly.
2. **The hook of each session asks only the front door.** `api_urls` holds one address, `http://127.0.0.1:4010`. In
   the hand-over the port is shut for about a second; the hook waits 2 seconds (`hook_secs`).
3. **The status command names the working copy.** `make status` runs `mix conductor.status`, which prints the copy
   that holds the lock, its port, its commit and the front door. It is a Mix task, not a shell script
   ([the allowed list](20261205053910-shell-scripts-on-an-allowed-list.md)).
4. **A Conductor with no copy opens no front door.** The tests, a PR preview and production on Coolify take no lock,
   so they never take port 4010.

## Alternatives

- **A proxy process on port 4010** that forwards to the copy that holds the lock. It is one more process to start,
  to watch and to keep alive, and it must read the lock on each request.
- **A socket unit of systemd** that hands port 4010 to the working copy. It needs root to install, and the hand-over
  would need a second path through systemd.

## Consequences

- A caller reaches the working copy at one address, whichever copy works.
- RollBack moves the front door with the lock: the old copy that takes the lock back starts its work, and its front
  door with it.
- A process outside Conductor that holds port 4010 stops the work of the copy that takes the lock: the port is
  Conductor's own.
- Each session keeps the addresses of its hook from its start: a session that started before this change asks ports
  4011 and 4012 until its Engineer starts again.
