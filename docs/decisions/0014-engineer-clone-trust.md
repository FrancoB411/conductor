# 0014: Conductor Trusts Each Engineer's Clone, Not the Engineer Folder

**Date:** Mon 2026-11-30

**Status:** accepted. The TechLead chose it in conductor#42. It replaces decision 1 of
[0010](0010-engineer-folder-trust.md). Decisions 2, 3 and 4 of 0010 stay.

## Context

ADR 0010 trusts the Engineer folder in `~/.claude.json`, because it said that "a trusted folder covers every folder
under it". That is false. Claude Code 2.1.302 looks for trust from its session folder up to the git root of that
folder, and stops there. Each Engineer's clone (`<folder>/<repo>-<n>`) is a git root, so the entry of the Engineer
folder never covers it.

At 11:51 AM EST on Mon 2026-11-30, the Engineer of conductor#39 showed the trust dialog, and the TechLead answered it
by hand. The tests of conductor#27 passed, because their stand-in `claude` looked at every parent folder up to `/`. The
stand-in and the code shared one false belief about the outside tool, so the tests could not find it false.

The harness already trusts each clone path (`priv/scripts/session-user.sh`), and its Engineers show no dialog.

## Decision

1. **ClaudeCode trusts the clone of each Card, one entry for each Card.** Before each start, it writes
   `projects.<folder>/<repo>-<n>.hasTrustDialogAccepted = true`. The clone need not exist when ClaudeCode writes the
   entry, so `start/1` keeps its order: settings, then the clone, then the session.
2. **The stand-in `claude` copies the real rule, and names the version it copies.** It looks for trust up to the
   nearest folder that holds `.git`, that folder included. When Claude Code changes its version, the Engineer checks
   the stand-in again.
3. **One check runs the real `claude`.** `scripts/test-claude-trust.sh` runs the `claude` of `PATH` in a clone under
   a temporary `HOME`, by hand on the workstation. A control run trusts the parent folder and must show the dialog;
   the check run uses the settings that ClaudeCode writes and must not. Claude Code shows the trust dialog before its
   login screen, so the check needs no login. With no `claude` on `PATH` (CI), it skips.
4. **No test writes to the real `~/.claude.json`.** `config/test.exs` sets the settings file to a file in
   `_build/test`, and each test that starts ClaudeCode sets a file in its own temporary folder.

## Consequences

- The Owner drags a Card into Build, and the Engineer starts with no trust dialog.
- `~/.claude.json` gets one more entry for each Card. Claude Code itself adds one entry for each folder it runs in, so
  the growth is the same as a user's. A later Card removes the entries of closed Cards if the file grows too large.
- The trust no longer covers other folders under the Engineer folder.
- A stand-in of an outside tool names the version it copies. A version bump shows which stand-in to check again.
