# 0015: An Engineer That Fails Twice Steps Back to Its First Prompt

**Date:** Mon 2026-11-30

**Status:** accepted. The Owner asked for it, and the TechLead wrote conductor#33.

## Context

After a snag, an Engineer session focuses in and patches narrower each time. A step back to the full context (AGENTS.md,
then the Card) usually solves it. Until now only the Owner did that, by hand, with `/clear` and the first prompt.
`CIGreen` has no fix Command, so a red CI changes no walk, and the StateKeeper published no Event for a second red
commit.

## Decision

1. **The StateKeeper records a `FailedCommits` Fact** from each `PullRequest` Fact: the commits of the pull request on
   which CI failed (`failure` or `error`), oldest first, each once. A new pull request number starts the list again. A
   Card with no failed commit has no such Fact. The Fact is saved with the other Facts (ADR 0011), so a restart keeps
   the count.
2. **The StateKeeper publishes `CardChanged` when the failed commits change**, also with no change of the walk. The
   Event carries the list, so the CommandPicker still picks from the Event alone.
3. **The CommandPicker picks `:step_back`** for a Card in Build with two or more failed commits. Its fingerprint is
   `<card>:step-back:<newest failed commit>`, so ObanUniqueJob runs one step back for each failed commit after the
   first.
4. **The StepBack Command** asks the Authorizer (Owner and system only), then asks the Engineer Adapter for a running
   Engineer. With none, it fails and Oban retries it: a skipped step back is never "completed".
5. **ClaudeCode types the step back into the `tmux` session:** Escape, `/clear`, Enter, the first prompt, Enter. Text
   goes as literal keys (`-l`), Enter as its own key, with a pause of `keys_pause` (500 ms) before each key after the
   first, as the harness types into a session. Escape stops a running turn, so `/clear` reaches an empty input line.
6. **The first prompt gets one sentence:** a branch `*/<n>-*` and a pull request that closes the Card may hold the
   Engineer's earlier work, and it starts from them. The prompt module gets the slot `{{number}}`.

## Alternatives

- **Count failures as "fix tried" markers with an iteration budget** (card-lifecycle.md, section 4). Rejected for now:
  the MarkerWriter does not exist, and a failed commit is a Fact that the GitHost Sensor reads already.
- **Restart the Engineer: kill the session and start it again.** Rejected: a new `claude` loses the Remote Control
  entry in the Owner's sidebar for a moment, and `/clear` costs less.
- **Send `/clear` with no Escape.** Rejected: while the Engineer works, Claude Code queues the typed line, and the
  step back would wait for the narrow turn to end.

## Consequences

- An Engineer that fails twice reads AGENTS.md and the Card again with no act of the Owner.
- Escape stops the Engineer's turn at once, also in the middle of a fix of the second failure.
- The step back depends on the keys of Claude Code's input line. A change of those keys needs a change of
  the private `step_back_keys/1` of `ClaudeCode`.
- At a third failure the Engineer steps back again. A question to the TechLead or the Owner is a later Card.
