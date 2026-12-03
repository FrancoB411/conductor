# 0025: Conductor Declines the Offer "Teach Auto Mode About Your Environment?" Before Each Start

**Date:** Thu 2026-12-03

**Status:** accepted. The Engineer chose it in conductor#96. It adds a third dialog to decisions 2 and 3 of
[0010](0010-engineer-folder-trust.md).

## Context

On Wed 2026-12-02 at 5:29 PM EST, the Engineer of conductor#77 showed the Claude Code dialog "Teach auto mode about your
environment?". Nobody answers a dialog in an Engineer's session, so the Card stopped for 6 hours.

Claude Code 2.1.316 makes this offer when these are true: a server flag is on, the user started Claude Code 5 times or
more, auto mode blocked 5 tool calls or more (`autoModeEnvSetup.denials` in `~/.claude.json`), and no answer declined
the offer. "Don't show again" writes `autoModeEnvSetup.dismissed = true`, and the offer never comes back. "Not now"
writes `autoModeEnvSetup.dismissedAt`, and the offer comes back after 7 days. "Yes" deletes `autoModeEnvSetup` and opens
a wizard that can scan the shell history and the other repos of the user.

All Engineers and the TechLead run as one Linux user, so they share one `~/.claude.json` and one count of blocks. The
count goes up in every session, so the offer comes from a count, not from a new version of Claude Code.

## Decision

1. **ClaudeCode writes the answer "Don't show again".** Before each start, it sets `autoModeEnvSetup.dismissed` to
   `true`. Claude Code then scans no shell history and no other repo.
2. **ClaudeCode keeps the other values of `autoModeEnvSetup`.** It adds `dismissed` to the object and keeps `denials`.
3. **An `autoModeEnvSetup` that is not a JSON object stops the start**, as decision 4 of 0010 says for the file.
4. **ClaudeCode does not use `skillOverrides["auto-mode-setup"] = "off"`.** That key is in `~/.claude/settings.json`,
   a file that Conductor does not write. The value `dismissed` is in the file that ClaudeCode already writes.

## Consequences

- An Engineer never waits on this offer, and auto mode learns nothing from the shell history or the other repos.
- A "Yes" in any session deletes the object. The next start of an Engineer writes `dismissed` again (decision 3 of
  0010).
- The stand-in `claude` of the tests copies the gate of the offer, so a test shows the offer when the file does not
  decline it.
- Claude Code can add a new one-time dialog in a new version or behind a new count. Each such dialog stops a Card until
  a person sees it, and needs a new value in this module.
