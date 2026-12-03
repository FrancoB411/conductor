# 0010: Conductor Trusts the Engineer Folder Once, and Adds to the Settings File

**Date:** Sun 2026-11-29

**Status:** accepted. The TechLead chose it in conductor#27.

**Mon 2026-11-30:** decision 1 failed: Claude Code looks for trust only up to the git root, and each clone is a git
root. [0014](0014-engineer-clone-trust.md) replaces decision 1 (conductor#42).

**Thu 2026-12-03:** [0025](0025-decline-auto-mode-setup.md) adds a third dialog to decisions 2 and 3: ClaudeCode
declines the offer "Teach auto mode about your environment?" (conductor#96).

## Context

Claude Code asks "Do you trust this folder?" the first time it runs in a folder. In auto mode it also asks once before
it reads outside the working directories. Nobody watches an Engineer's session, so each new Engineer waited on the
first dialog until the TechLead answered it by hand (conductor#19 and conductor#31).

Claude Code has no CLI flag or settings key that skips the trust dialog. It reads the answer from `~/.claude.json`:
`projects.<folder>.hasTrustDialogAccepted`, and a trusted folder covers every folder under it. The top-level value
`hasSeenAutoModeOutsideReadPrompt` marks the read dialog seen.

The harness solves this with a new `~/.claude.json` for each Card's own Linux user at each start. Conductor's Engineers
run as the Linux user of Conductor, and that file also holds the user's other projects, MCP servers and login.

## Decision

1. **ClaudeCode trusts the Engineer folder, not each clone.** One entry covers every clone under the folder.
2. **ClaudeCode adds the two values to the settings file and keeps every other value.** It never writes a new file over
   an old one. It writes through a temporary file and a rename, and only when a value is missing.
3. **ClaudeCode checks the two values before each start.** A Claude Code session of the same user can save its own copy
   of the file and drop the entry, so the next start adds it again.
4. **A settings file that is not a JSON object stops the start.** ClaudeCode starts no session and returns an error
   that names the file, so it never breaks a file it does not understand.

## Consequences

- The Owner drags a Card into Build, and the Engineer starts with no hand step.
- The trust covers every folder under the Engineer folder, not only the clones of Conductor.
- When each Card gets its own Linux user, the harness solution is the way to go: a new settings file for each user at
  each start.
