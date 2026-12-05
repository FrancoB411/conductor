# The Tool Policy

## Purpose and Goals

> "can you guarantee you won't forget to check that? No you can't. So it's not really a change, It's a promise you can't keep." (the Owner, 2026-11-08)

This guide explains how Conductor decides which commands the TechLead and an Engineer may run. It also explains what
a refused command tells the session, and how the Owner lifts one refusal in plain text. Last, it explains how a
refusal by the coding tool's own guard, which no rule of the policy lifts, reaches the TechLead (section 6).

The design moves three goals forward:

- **Speed.** Each refusal names the tool that does the job, so the session uses the right tool at the next try.
- **Legibility.** The rules of what a session may run, and every override, live in one policy: the Authorizer policy
  of [Security and Policy](security-and-policy.md#2-authentication-and-authorization).
- **Reliability.** The coding tool's own settings keep each deny rule, so a broken hook still refuses the command.

The [decision log](../../docs/decisions/README.md) holds why each rule of this guide is as it is.

conductor#72 built sections 1 to 4. Section 5 waits for the EngineerState Sensor. conductor#222 built section 6.

---

## 1. The Rule

- **A refused command is a deny rule of the Authorizer policy.** The Authorizer policy (LetMe) holds one action for
  a command that a session runs. The policy allows that action for the TechLead role and for the Engineer role. Each
  deny rule of the action refuses one command pattern for one role, for example `git push origin master` for the
  TechLead.
- **Each deny rule names `use`.** The `use` line is one line. It names the tool that does the job and how to call it,
  for example "use `~/projects/dendral-platform/scripts/push-note.sh`: it pushes a note to master for you". When no tool does the job, the `use`
  line says why the policy refuses the command.
- **The tool is an allow rule of the same policy.** The policy allows the tool that a `use` line names. No second
  list exists: no shell list in the harness, and no list in a skill.
- **The policy still denies by default.** The Authorizer refuses the command action for every other role and for a
  session that it cannot prove. A Command or a query that the policy does not name stays refused, as before.
- **The deny rules today.** The TechLead and each Engineer may not do these five things:
  - push to master (`use`: `~/projects/dendral-platform/scripts/push-note.sh` for a note, the Card's pull request for
    code). The rule reads the arguments of the `git push` command only, so a pull request whose base is master passes;
  - remove the label `change/irreversible` (`use`: ask the Owner);
  - send a request to `/api/hooks/` or to the `grant` Command, run the hook script, or read a token file;
  - type into the TechLead's pane;
  - write its own settings file or the hook script.

  The last three rules protect the Owner's grant: no session can write a line in the Owner's name, and no session can
  turn the policy off. Every session runs as the Linux user of Conductor, so each one can read the TechLead's token
  file. Until conductor#107 gives each Card its own Linux user, the rules refuse each command that names the token
  folder, the hook script or the route of the chat. A refusal never
  stops the Card: the session reads the `use` line and goes on.
- **A deny rule can name one role and how the command runs.** The TechLead may not run a long command, such as
  `make start` or `mix test`, in the foreground (`use`: the same command with `run_in_background: true`), so the
  Owner always gets an answer while it runs. The rule refuses the TechLead only, and only when the Bash call's
  `run_in_background` is not true.

## 2. The Adapter

- **The Adapter writes the coding tool's settings from the policy.** The AI Coding Tool module of the Engineer
  Adapter (ClaudeCode today) reads the policy and writes the settings of each session, TechLead or Engineer, before
  the session starts. The settings hold the deny rules and one hook that runs before each tool call.
- **The settings file is the session's local settings.** ClaudeCode writes `.claude/settings.local.json` in the folder
  of the session. Claude Code reads this file again while the session runs, so a grant takes effect at once. Claude
  Code reads a file of `--settings` only at its start, so ClaudeCode does not use one. The folder of an Engineer is
  its clone, and git ignores the file there. The folder of the TechLead is `<Engineer folder>/tech-lead`, because the
  Owner's own session runs in the TechLead's old folder, and must not get the TechLead's rules.
- **The deny rules stay in the settings.** The hook asks Conductor first and prints the `use` line. When the hook
  breaks, or Conductor does not answer, the deny rule of the settings still refuses the command. That refusal shows
  no `use` line. A rule whose command the patterns of Claude Code cannot name has no deny rule in the settings, so
  only the hook refuses it. The rule for the label Irreversible is such a rule: the Gitea tool names a label by its
  number.
- **The Adapter owns the hook file.** The hook script lives in `priv/adapters/claude_code/`, as every file of an
  Adapter does ([Modules](modules.md#7-conductoradapters-libconductoradapters)).
- **Another coding tool gets another module.** A new AI Coding Tool needs a new module of the Engineer Adapter, which
  turns the same policy into that tool's own settings and hook. The policy does not change.

## 3. The Hook

- **The hook sends each command to the API.** Before each command, the hook sends the command to Conductor's API with
  the session's token: the Engineer token or the TechLead token
  ([Security and Policy](security-and-policy.md#3-engineer-isolation-and-tokens)). The route is
  `POST /api/hooks/pre_tool_use`. The hook tries the port of Blue, then the port of Green, because either copy can
  run.
- **The Authenticator and the Authorizer answer.** The Authenticator checks the token and builds the scope. The
  Authorizer answers allow, or deny with the `use` line of the rule.
- **The hook prints the `use` line.** On a deny, the hook prints the `use` line as the reason of the refusal. The coding
  tool shows the reason to the session, so the session calls the named tool next.
- **The hook waits 2 seconds at most.** When the API does not answer in time, the hook gives no answer, and the coding
  tool's settings decide. The deny rules of the settings still refuse each refused command.

## 4. The Owner's Override

- **The Owner grants an override in plain text.** Some refusals are right in general and wrong once. The Owner then
  writes one line, for example "the tech lead may push the vault to master once", in the TechLead's chat. The
  TechLead's UserPromptSubmit hook sends the line to `POST /api/hooks/user_prompt_submit`, and the grant is the
  Owner's. The Owner can also send the line from the Owner's own terminal with the `grant` Command. The Authorizer
  reads the parts of the grant into fields, and Conductor keeps the Owner's line as written. The Owner edits no
  settings file.
- **The line has a fixed form.** No AI reads the line. Conductor reads three forms:
  - `<who> may <what> once` (or `twice`, or `<n> times`), where `<who>` is "the tech lead" or "the engineer of
    `<repo>#<n>`", and the words of `<what>` name one deny rule;
  - `remove Irreversible from <repo>#<n>`, which lets the TechLead remove the label once;
  - `withdraw the grants of <who>`.

  Any other line of the chat grants nothing.
- **Only the Owner role grants.** The Authorizer refuses the `grant` Command for every other role. The TechLead or an
  Engineer can ask the Owner for a grant.
- **One grant covers one account and one rule.** A grant names the account that it covers, the deny rule that it
  lifts, and the Card or the count of uses that it is for.
- **A grant ends at the first of four events.** The count of uses runs out. Its Card reaches Done. Its time limit
  (`write_grant_max_min`) passes. The Owner withdraws it.
- **The StateKeeper records each grant as a Fact of the account.** It keeps each grant and each use of a grant in the
  store of the Facts of an account, with the time and the reason of its end. A grant for a Card ends when the Card
  reaches Done. A grant whose time limit passes ends at the next command of its account.
- **The Authorizer reads the grant.** A deny rule with a live grant for the account answers allow, and the Authorizer
  records the use.
- **The Adapter closes the one gap.** The deny rule of the settings would refuse a granted command. So the Adapter
  writes no deny rule for a command that has a live grant, and writes the deny rule again when the grant ends. The
  harness grant of `pull_request_approve_locked_files_on_grant` (harness#578) works the same way.

## 5. The Events

- **The hook call is also a session event.** This rule is not built yet. The EngineerState Sensor builds it:
  [card 121: Conductor knows from the Engineer's hooks if it is working, idle or asking, with no state file (the EngineerState Sensor)](http://127.0.0.1:3000/dendral/conductor/issues/121).
  The same API call tells Conductor that the session started a tool call. The API hands it to the EngineerState
  Sensor, which records it as a Fact ([Loop and State](loop-and-state.md)). The hook makes one call for the decision
  and the event.
- **The session's wrapper sends the exit.** A process that crashes sends no hook. So the ClaudeCode Adapter runs the
  AI Coding Tool of each Engineer in a wrapper, the program of its tmux session. When the tool ends, also after a crash
  or a signal, the wrapper sends the Card, the exit code and the start of the session to
  `POST /api/hooks/session_end` with the Engineer token. Then the wrapper ends with the exit code of the tool. The
  tool stays in the foreground of the session's terminal, so it gets Ctrl-C, a resize and the hang-up of the session as
  it does with no wrapper.
- **Only the Engineer of the Card reports its end.** The Authorizer refuses a report that names another Card than the
  token's Card, and Conductor records nothing for that Card.
- **The API counts the tokens.** No hook carries token counts. So the SessionEnd Sensor counts the tokens of the
  session from the transcripts of the AI Coding Tool in the Card's clone, written since the start of the session. The
  StateKeeper records the exit code, the token counts and the time of the end as a Fact of the Card. The wrapper reads
  no transcript and parses no JSON.
- **The wrapper waits as long as the hook.** The wrapper waits for the API no longer than the hook does (section 3),
  so a session ends in 3 seconds or less after its tool. A report that the API does not take goes to the log of the
  session, beside the Card's clone.

## 6. The Guard of the AI Coding Tool

- **The guard is not the policy.** The AI Coding Tool has a guard of its own: Claude Code's auto mode classifier
  refuses a call that it judges unsafe. The guard belongs to the tool, so no deny rule, grant or setting of Conductor
  lifts its refusal. Conductor only learns of the refusal, and tells a person.
- **The Engineer's hook reports each refusal.** The settings of each Engineer hold a `PermissionDenied` hook. Claude
  Code runs it after its guard refuses a call. The hook sends the call and the guard's reason to
  `POST /api/hooks/permission_denied` with the Engineer token, as the hook of section 3 does, and prints nothing: the
  refusal stands. Only the Engineer of a Card reports, and only for its own Card.
- **A refusal of a call that the Card names is a Wait for the TechLead.** The Refusals Sensor sends the refusal as a
  Fact of the Card. The StateKeeper looks for the line of the Card's text that names the call: the line with the most
  words of the call, such as the name of a package. When a line names the call, the Card gets a Wait with the Cause
  `guard-refused` on the TechLead's to-do list. The Wait quotes the refused call, the guard's reason and the Card's
  line. A call that no line of the Card names gives no Wait: the Engineer finds another way by itself.
- **One call on one commit gives one Wait.** The same call, refused again on the same newest commit of the Card's pull
  request, records nothing. Before the Card has a pull request, its commit is empty.
- **A person's prompt ends the Wait.** The Wait holds while the Engineer works on, because only a person decides a
  refusal that no setting lifts. The TechLead or the Owner answers it with a prompt to the Engineer. The prompt ends
  the Wait, and the refusal stays answered. A prompt of Conductor ends nothing. As every Wait does, it becomes a Delay
  for the Owner when its time budget of 30 minutes passes.
