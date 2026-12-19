# The state of each AI session comes from its hooks, through the API

## Context

Each Engineer's hooks wrote a state line into a file, and the Poller read that file
([conductor#53](https://git.dendral.net/dendral/conductor/issues/53)). The file lost a line when two hooks ran at once,
and the end of any tool, also a subagent's, ended an asking Stop while the Owner's dialog was still open. An Engineer
that wrote "I'm blocked, a person must change AGENTS.md" got the Cause `no-reason`, so the Owner's list did not show
it ([conductor#173](https://git.dendral.net/dendral/conductor/issues/173)). The hooks of each session already reached the
API for the tool policy and the reply scan.

## Decision

The TechLead decided five points in [conductor#121](https://git.dendral.net/dendral/conductor/issues/121), and the
Engineer added a sixth while it built them:

1. **One push Sensor, as SessionEnd.** The hook route hands each hook of an Engineer or of the TechLead that it answers
   with success to the EngineerState Sensor. The sessions also send `UserPromptSubmit` and `Notification`. The Sensor
   takes the time from the Clock, never from the hook, and sends one `EngineerHook` Fact to the StateKeeper. The
   StateKeeper is one process, so it gives each hook of a session its own sequence number, and none is lost.
2. **The real dialog.** A dialog opens at a `Notification` of a permission dialog, or at the `PreToolUse` of
   `AskUserQuestion` of the main agent. It closes only at `UserPromptSubmit`, or at the `PostToolUse` of the main
   agent. A hook input with an `agent_id` comes from a subagent: it changes no state. A real session of Claude Code
   2.1.316 shows that each hook of a subagent carries `agent_id`, and no hook of the main agent does
   (`test/fixtures/hooks/subagent_session.jsonl`).
3. **An Engineer that waits for a person is asking, whatever its words.** In Build, an idle Engineer whose Card has no
   pull request and no CI gets `owner-decision`, not `no-reason`. The text rule of `Conductor.Core.Stops` stays for the
   other cases ([conductor#94](https://git.dendral.net/dendral/conductor/issues/94)).
4. **The Wake Command stays out.** [ADR 0026](0026-record-stops-before-checks.md) holds: a Stop starts no Command. The
   terms `Waiting` and `Delayed` come back with the meaning that this Card builds.
5. **The TechLead's state line goes too.** One change removes the hooks file and the state line of both Roles. The
   hooks of each session live in its tool policy settings only, so each hook runs once.
6. **The Commands read whether a session is between turns in `Conductor.Turns`.** Runtime runs the Commands, so a
   Command may not call the StateKeeper. The StateKeeper writes the answer into an ETS table that it owns, and the
   Commands read it, as `Conductor.Tokens` holds the secret of the tokens in memory for each group.

## Consequences

- No hook writes a file, and no Poller reads one. The Engineers Sensor reads only which sessions run.
- The StateKeeper keeps one state for each running session, and saves it in the `session_states` table, so a restart
  of Conductor, such as a Deploy, keeps it: an idle Engineer sends no hook until its next prompt, and its open Stop and
  its place between turns must outlive the restart, as the state file did. The `SessionEnd` Fact removes the state,
  and an `Engineers` Fact removes the state of each session that no longer runs. The table is new, and the old code
  reads no table that it does not know, so a RollBack needs no second Card.
- An Engineer that a release before this one started keeps its old hooks file until its next start. Its tool policy
  settings get the new hooks at its next session start, so until then Conductor sees only its tool calls, its replies
  and its tool outputs.
- A subagent's permission dialog that the Owner approves stays open in the state until the main agent's next tool end
  or prompt, so its `owner-decision` Stop may last longer than the dialog.
