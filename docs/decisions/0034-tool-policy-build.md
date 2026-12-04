# 0034: The Build of the Tool Policy: Local Settings, a Hook per Session, and the Owner's Grant from the TechLead's Chat

**Date:** Thu 2026-12-03

**Status:** accepted. The Engineer of conductor#72 made these choices in the build of ADR 0020. The Owner checks them at
the pull request review.

## Context

ADR 0020 gave the design of the tool policy; conductor#72 builds it. The build met five facts that the design did not
name:

- Claude Code 2.1.316 refuses a command that a deny rule of its settings names, even when a PreToolUse hook answers
  allow. The Engineer tested it with `claude -p`.
- Claude Code reads `.claude/settings.local.json` of the session's folder again when the file changes. It reads a file
  of `--settings` only at its start. The Engineer tested both.
- The TechLead runs with `--settings` in `~/projects/dendral-platform`. The Owner's own session runs in the same folder.
- No Clock Sensor exists, but only the Clock may read the system clock (boundary rule 8). A grant needs a time limit.
- No front door exists on port 4010. Blue answers on 4011 and Green on 4012.

## Decision

1. **The deny rules are `deny refused_by: <rule>` of the action `:run_command`.** `Authorizer.ToolPolicy` holds what
   each rule matches, its `use` line, its Claude Code patterns and the words of a grant that name it. The Authorizer
   reads the list of rules from the policy, so the policy stays the one list.
2. **The settings are the session's `.claude/settings.local.json`.** The ClaudeCode Adapter writes the deny rules and
   the hook there, and keeps every other value of the file. A grant that starts or ends hands the Command
   `write_settings`, which writes the file again without the lifted rules. The clone's `.git/info/exclude` names the
   file, so no commit holds it.
3. **The TechLead gets its own folder, `<Engineer folder>/tech-lead`.** Its local settings must not reach the Owner's
   session. The TechLead's launcher is outside Conductor, so the Owner moves the TechLead's start into that folder.
4. **One hook script for both hooks.** `priv/adapters/claude_code/api_hook.sh` posts the hook input to
   `/api/hooks/<name>`, tries the port of Blue and then of Green, and waits 2 seconds in all. On any failure it prints
   nothing, so the settings decide. The script asks with `answer=claude_code`, and the API answers a deny in the form
   of a Claude Code hook. The script prints that answer as it is, so it needs only `curl` and no `jq`: CI's image and a
   session's machine may lack `jq`, and with no `jq` each refusal lost its `use` line.
5. **The Owner's grant comes from the TechLead's chat.** The TechLead's UserPromptSubmit hook sends each line. A line
   in one of three fixed forms is a grant or a withdraw of the Owner. Two deny rules keep a session from writing such a
   line: one refuses a request to `/api/hooks/` or to the `grant` Command, and one refuses typing into the TechLead's
   pane. The Owner can also send the line with the `grant` Command from the Owner's terminal.
6. **The grant has its own store.** The tables `grants` and `grant_uses` hold the Facts of an Account. The StateKeeper
   alone writes them, through `StateKeeper.Grants`. A row stays after its grant ends, with the time and the reason.
7. **The Clock Sensor reads the time on demand.** `Conductor.Inputs.Sensors.Clock.now/0` is the one read of the
   system clock. The API reads it and hands the time to the StateKeeper. A grant whose time ran out ends at the next
   command of its Account.

## Alternatives

- **The hook answers allow for a granted command, and the settings keep the deny rule.** Rejected: Claude Code
  refuses the command anyway (fact 1).
- **A `--settings` file for each session.** Rejected: Claude Code does not read it again, so a grant needs a restart
  of the session (fact 2).
- **No deny rules in the settings; the hook refuses alone when the API is down.** Rejected: a hook that breaks (a
  missing `jq`, a crash) then lets every refused command run. ADR 0020 keeps the deny rules in the settings for this.
- **The TechLead's settings in `~/projects/dendral-platform`.** Rejected: the Owner's session would get the TechLead's
  rules and its hook would act with the TechLead's token (fact 3).
- **A Clock that ticks each second and updates the StateKeeper.** Deferred: the guide's design, but a Card of its own.

## Consequences

- A refused command names its tool for the TechLead and every Engineer, as soon as their sessions run with the new
  settings. An Engineer gets them at its next start.
- The TechLead gets the policy only when the Owner starts it in `<Engineer folder>/tech-lead`. Until then, no TechLead
  command passes the policy.
- The rule for the label Irreversible has no Claude Code pattern, so only the hook refuses it. It refuses each label
  removal on an Irreversible Card, because the Gitea tool names labels by number.
- A session can still pass a rule with a command the patterns do not catch, for example a script that runs `git push`.
  The rules catch the common forms. conductor#107 gives each Card its own Linux user, which ends this gap at the
  root.
- Each grant that a session starts with is not lifted in its settings until the next start or end of a grant of its
  Account. A Card's Done ends its grants, but writes no settings.
- The hook call is no session event yet, and no wrapper sends the exit or the token counts. The EngineerState Sensor
  (Card 8) builds them.
