# 0026: Everything That Stops a Card Is a Bug: Conductor Records Each Stop First

**Date:** Wed 2026-12-02

**Status:** accepted. The Owner gave the rule on Tue 2026-12-01 (conductor#53) and answered the Engineer's design on
Wed 2026-12-02 (conductor#53, comments 45447, 45470 and 45471).

## Context

The Owner's goal is that a Card does not go idle. On Tue 2026-12-01 at 9:35 AM EST, three Engineers were idle, and no
record said why: conductor#34 waited on the Owner for 8 h 50 min, conductor#33 waited for the merge of conductor#34,
and the session of the closed conductor#42 still ran. The harness answered each such Stop with a new blocking check,
and the checks stopped more Cards. The Owner: "conductor seems to work better at getting work done, because of our
'fix it and get it back to work' approach vs Harness's don't pass it if anything is wrong approach."

Conductor knew the Facts of each Card, but not the state of its Engineer, and it kept no history.

## Decision

1. **The Owner's rule.** Everything that stops a Card is a bug, also when a CheckStep worked as written. Conductor
   records each Stop and its Cause first. The fix of a Cause comes from the data, the Cause that costs the most time
   first. No new blocking check comes from a Stop without data.
2. **A Stop is a record, not a check.** A Stop puts nothing into the Facts of a Card and publishes no Event, so it
   runs no Command, moves no Card and writes no comment. The Rules are a pure function in the core
   (`Conductor.Core.Stops`); the StateKeeper's helper `StopRecorder` writes their result, and a test fails when either
   module names the EventBus, a Command or an Adapter.
3. **The Engineer's state comes from its hooks, as a state line.** ClaudeCode writes six Claude Code hooks to a file
   beside the clone and starts `claude --settings` with it, so the hooks stay out of the clone. Each hook replaces one
   line in `<folder>/<repo>-<n>.state`, a file of mode 600: the time, the hook name and the hook input. The `Stop` hook
   input holds the last message, so Conductor reads no transcript. The `PostToolUse` hook writes the hook name and the
   time only, never the tool's input or output, and only over an asking line (`Notification` or `PreToolUse`): so a
   tool call never hides the sender of the prompt before it. The Engineers Sensor reads the lines on each Poller pass. This is a shortcut: Card 8
   takes the hooks as webhooks through the API. Its limit: the Sensor sees only the newest line of a pass, so when two
   hooks write in one 10-second pass, Conductor can give the end of a Stop to the wrong party (a prompt and the
   Engineer's next turn end in one pass give the end to the Engineer). We accept this until Card 8 receives each hook.
4. **The time.** The Clock Sensor is the only reader of the system clock (rule 8 of the Boundary guide), and it sends
   a Clock Fact at the end of each Poller pass. The StateKeeper records the Stops at that time. A state line carries
   the time that its hook wrote, as the tool's own record, so a Stop that a prompt ends ends at the prompt. The
   StateKeeper replies to the Clock Fact first and writes the Stops after the reply, so the Poller pass does not wait
   for the writes. The next call to the StateKeeper (the next pass's first Fact) waits in its queue behind them, with
   the default call timeout of 5 seconds. Its limit: the writes of one pass must end within the pass interval
   (10 seconds) plus 5 seconds, or that call exits and the next pass fails. A pass writes only the Cards whose Stop
   changes, so this holds while SQLite answers.
5. **Who ended a Stop.** A prompt with `from=tech-lead` is the TechLead's; a prompt with `from=conductor` (the prompt
   files) is Conductor's; any other prompt is the Owner's. A tool that runs after a permission dialog or an
   `AskUserQuestion` dialog (the `PostToolUse` hook, on every tool) shows that the Owner answered: the Owner ends the
   asking Stop. It has two limits. First, any tool that ends while a dialog is open (a subagent's tool, for one) ends
   the asking Stop before the Owner answers, so the Stop is too short. Second, the `PostToolUse` hook checks the line
   and then renames its own line over it: a new asking line that another hook writes between the check and the rename
   is lost, so Conductor misses that asking Stop. We accept both until Card 8: its EngineerState Sensor reads the real
   dialog, and a lock (`flock`) around the check and the write is the full fix of the race. The Engineer ends a Stop when it worked by itself and stopped again. The close of the Card, the end
   of its session, or another Fact of the Card end the rest.
6. **Two fixed values for now.** The Time budget of the merge is 10 minutes (conductor#94 sets it from merge history).
   Every pull request counts as reversible until Card 6b reads the `Irreversible` label; an irreversible green pull
   request is then `owner-decision`.
7. **The table.** The StateKeeper owns `stops`: one open Stop for each Card at most, and the Stops that ended more
   than 56 days ago go once a day. The Punch list Query that ranks the Causes comes with conductor#94, after the API
   of Card 7: no read from outside Conductor until then (rule 10 of the Boundary guide).

## Alternatives

- **A Stop from the Card Facts only** (a Card with no new Fact for some minutes). Rejected: it cannot tell
  `owner-decision` from `no-reason`, and `owner-decision` was the biggest Stop of the first data.
- **The hooks in `.claude/settings.local.json` of the clone.** Rejected: the Engineer could commit the file.
- **An appended log of every hook.** Rejected: the Stops need only the newest state, and one line has a fixed size.
- **A Rule for `card-dependency` and a Command that changes a Cause.** Not now: a Command comes in through the API
  (Card 7). A Card dependency shows as `no-reason`, with the Engineer's last message as its text.

## Consequences

- The Owner and the TechLead get data on why Cards stop, before they build a fix.
- An Engineer that started before this decision has no hooks, so Conductor records no Engineer Stop for it until its
  next start.
- A Stop shorter than one Poller pass (10 seconds) can go unseen, because each hook replaces the last line.
- A restart of Conductor starts the merge Time budget of a waiting pull request again.
