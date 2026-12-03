# 0025: ClaudeCode Declines the Offer "Teach Auto Mode About Your Environment?"

**Date:** Thu 2026-12-03

**Status:** accepted. The Engineer chose it in conductor#96. It adds a third dialog to decisions 2 and 3 of
[0010](0010-engineer-folder-trust.md).

## Decision

Before each start, ClaudeCode writes `autoModeEnvSetup.dismissed = true` in `~/.claude.json`. This is the answer
"Don't show again". ClaudeCode keeps the other values of `autoModeEnvSetup`. A value that is not a JSON object stops
the start, as in decision 4 of 0010.

ClaudeCode does not set `skillOverrides`. That key is in `~/.claude/settings.json`, and Conductor does not write that
file.

## Context

- The Engineer of conductor#77 waited 6 hours on this offer. Nobody answers a dialog in an Engineer's session.
- Claude Code makes the offer after auto mode blocks 5 tool calls.
- All Engineers share one Linux user, so they add to one count.
- "Yes" opens a scan of the shell history and the other repos.

## Consequences

- An Engineer never waits on this offer.
- Claude Code scans no shell history and no other repo.
- A "Yes" in a session deletes the value. The next start writes it again.
- A new one-time dialog in Claude Code stops a Card again, until ClaudeCode answers it too.
