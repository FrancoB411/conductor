# 0013: Conductor Starts Each Engineer With Remote Control, Named for Its Card

**Date:** Mon 2026-11-30

**Status:** accepted. The Owner asked for it, and the TechLead wrote conductor#44. It adds to item 3 of
[0005](0005-engineer-start.md) and changes no other item.

## Context

The Owner opens a Claude Code session from the sidebar of the Claude desktop app, on the laptop or on any device of the
same Claude account. A session shows there only when it starts with Remote Control. The TechLead, the COO and the
harness card sessions start with it (`dendral-platform/scripts/session-user.sh`). Conductor started each Engineer as
`claude <prompt>`, so on Mon 2026-11-30 the Owner could not see the Engineers of conductor#27, #31, #37 and #39.
Conductor now moves to the workstation (ADR 0012), so the sidebar is the Owner's only easy view of an Engineer.

## Decision

1. **ClaudeCode starts `claude` with two flags:** `--name card-<repo>-<n>` and `--remote-control card-<repo>-<n>`,
   before the Card's first prompt. The command stays a program and an argument list with no shell.
2. **Both names are the name of the `tmux` session** (0005, item 1), so the sidebar name, the session name and the
   `tmux` name agree.
3. **The start does not wait for the registration.** ClaudeCode starts the session, as before, and returns.

## Alternatives

- **Wait up to 60 s for the registration and fail the start when it does not come**, as
  `dendral-platform/scripts/card-spawn.sh` does. Rejected for now: a failed start leaves the `tmux` session, and the
  guard (`running?/1`) then starts nothing. The action on a failed registration needs its own Card.
- **Edit item 3 of 0005.** Rejected: the decision log keeps the decision of an old record as written.

## Consequences

- The Owner sees and opens each new Engineer in the sidebar, named for its Card.
- An Engineer that fails to register still runs, and Conductor does not see the failure. Only the Owner sees it, as a
  missing name in the sidebar.
- The Engineers share the Linux user and the Claude login of the TechLead (ADR 0010), so they register with that login.
  The smoke check of conductor#44 proves it on the workstation.
