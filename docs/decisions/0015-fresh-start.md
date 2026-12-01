# 0015: An Engineer That Fails Twice Gets a Fresh Start

**Date:** Mon 2026-11-30

**Status:** accepted. The Owner asked for it, and the TechLead wrote conductor#33.

## Context

After a snag, an Engineer session focuses in and patches narrower each time. A Fresh Start from the full context
(AGENTS.md, then the Card) usually solves it. Until now only the Owner did that, by hand, with `/clear` and the first
prompt. `CIGreen` has no fix Command, so a failed CI does not change the Walk that the StateKeeper computes, and the
StateKeeper published no Event for a second failed commit.

## Decision

1. **The StateKeeper records a `FailedCommits` Fact** from each `PullRequest` Fact: the commits of the pull request on
   which CI failed (`failure` or `error`), oldest first, each once. The StateKeeper starts a new list for a new pull
   request. A Card with no failed commit has no such Fact. The StateKeeper saves the Fact with the other Facts
   (ADR 0011), so a restart keeps the count.
2. **The StateKeeper publishes `CardChanged` when the failed commits change**, also with no change of the Walk. The
   Event carries the list, so the CommandPicker still picks from the Event alone.
3. **The CommandPicker picks `:fresh_start`** for a Card in Build with two or more failed commits. Its fingerprint is
   `<card>:fresh-start:<newest failed commit>`, so ObanUniqueJob runs one Fresh Start for each failed commit after the
   first.
4. **The FreshStart Command** asks the Authorizer (Owner and system only), then asks the Engineer Adapter for a running
   Engineer. With none, it fails and ObanUniqueJob runs it again: a skipped Fresh Start is never "completed".
5. **ClaudeCode types the Fresh Start into the `tmux` session:** Escape, `/clear`, Enter, the first prompt, Enter.
   ClaudeCode sends text as literal keys (`-l`) and sends Enter as a separate key. It waits `keys_pause` (500 ms)
   before each key after the first, as the harness does when it types into a session. Escape stops a running turn, so
   `/clear` reaches an empty input line.
6. **The first prompt puts the intentions before the code.** The Engineer reads AGENTS.md first, then the Card in full:
   its story, its scenarios and its Definition of Done. Only then does the Engineer look at the code. A branch
   `*/<n>-*` and a pull request that closes the Card may hold earlier work. The Engineer judges that work against the
   Card: it keeps what serves the Card and changes what does not. ClaudeCode fills the new slot `{{number}}` of the
   first prompt.

## Alternatives

- **Count failures as "fix tried" markers with an Iteration budget** (card-lifecycle.md, section 4). Rejected for now:
  the MarkerWriter does not exist, and a failed commit is a Fact that the GitHost Sensor reads already.
- **Restart the Engineer: kill the session and start it again.** Rejected: a new Claude Code session loses the Remote
  Control entry in the Owner's sidebar for a moment, and `/clear` costs less.
- **Send `/clear` with no Escape.** Rejected: while the Engineer works, Claude Code queues the typed line, and the
  Fresh Start would wait for the narrow turn to end.

## Consequences

- An Engineer that fails twice reads AGENTS.md and the Card again with no act of the Owner.
- Escape stops the Engineer's turn at once, also in the middle of a fix of the second failure.
- The Fresh Start depends on the keys of Claude Code's input line. A change of those keys needs a change of
  the private `fresh_start_keys/1` of `ClaudeCode`.
- At a third failure the Engineer gets a Fresh Start again. A question to the TechLead or the Owner is a later Card.
