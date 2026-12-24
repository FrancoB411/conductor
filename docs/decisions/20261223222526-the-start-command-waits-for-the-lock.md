# The Start Command Waits for the Lock

**Date:** Wed 2026-12-23

**Status:** accepted. The TechLead picked the option in
[card 738: "conductor start" waits until a copy works and then names it, instead of ending a good start with "Conductor does not work"](https://git.dendral.net/dendral/conductor/issues/738),
and the Owner moved the Card into Build. It adds to
[systemd runs Conductor and its root step](20261220194602-systemd-runs-conductor-and-its-root-step.md), which stays the
record of the command `conductor`.

## Context

The unit `conductor` ends its start when the tmux session of the new copy exists. The copy still boots then, and holds
no Lock. So `conductor start` said "Conductor does not work" after a good start, and exited with 0. A copy that crashed
at boot gave the same line and the same exit code.

## Decision

1. **The command waits.** `conductor start` looks at the Lock twice a second, for at most 2 minutes. When a copy holds
   the Lock, it names the copy and exits with 0.
2. **A failed start is an error.** When the tmux session of the copy is gone, or the time is over, the command prints
   the last 20 lines of the server log and exits with 1.
3. **The command hides secrets with its own `sed` rules.** The command runs without Elixir, so it cannot call
   `Conductor.Core.Helpers.Redact`. A test runs both filters on the same lines.

## Alternatives

- **The unit waits (`Type=notify`).** It changes the unit that starts Conductor, just before a release.
- **Only new words for the line.** A crash still looks like a good start.

## Consequences

- A script can trust the exit code of `conductor start`.
- A start by systemd at boot does not wait: `conductor status` names the copy that works.
- A new secret form in `Conductor.Core.Helpers.Redact` needs the same form in `scripts/conductor`.
- The Owner runs the one-time setup again to get the new command, because the installed command is a root-owned copy.
