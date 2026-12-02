# The Tool Policy

This guide explains how Conductor decides which commands the TechLead and an Engineer may run. It also explains what
a refused command tells the session, and how the Owner lifts one refusal in plain text.

The design moves three goals forward:

- **Velocity.** Each refusal names the tool that does the job, so the session uses the right tool at the next try.
- **Legibility.** The rules of what a session may run, and every override, live in one policy: the Authorizer policy
  of [Security and Policy](security-and-policy.md#2-authentication-and-authorization).
- **Reliability.** The coding tool's own settings keep each deny rule, so a broken hook still refuses the command.

Nothing here is built yet. The Engineer Adapter Card builds it after the walking skeleton
([ADR 0020](../../docs/decisions/0020-tool-policy.md)).

---

## 1. The Rule

- **A refused command is a deny rule of the Authorizer policy.** The Authorizer policy (LetMe) holds one action for
  a command that a session runs. The policy allows that action for the TechLead Role and for the Engineer Role. Each
  deny rule of the action refuses one command pattern for one Role, for example `git push origin master` for the
  TechLead.
- **Each deny rule names `use`.** The `use` line is one line. It names the tool that does the job and how to call it,
  for example "use `scripts/push-note.sh`: it pushes a note to master for you". When no tool does the job, the `use`
  line says why the policy refuses the command.
- **The tool is an allow rule of the same policy.** The policy allows the tool that a `use` line names. No second
  list exists: no shell list in the harness, and no list in a skill.
- **The policy still denies by default.** The Authorizer refuses the command action for every other Role and for a
  session that it cannot prove. A Command or a Query that the policy does not name stays refused, as before.

## 2. The Adapter

- **The Adapter writes the coding tool's settings from the policy.** The AI Coding Tool module of the Engineer
  Adapter (ClaudeCode today) reads the policy and writes the settings of each session, TechLead or Engineer, before
  the session starts. The settings hold the allow rules, the deny rules, and one hook that runs before each tool call.
- **The deny rules stay in the settings.** The hook asks Conductor first and prints the `use` line. When the hook
  breaks, or Conductor does not answer, the deny rule of the settings still refuses the command. That refusal shows
  no `use` line.
- **The Adapter owns the hook file.** The hook script lives in `priv/adapters/claude_code/`, as every file of an
  Adapter does ([Modules](modules.md#7-conductoradapters-libconductoradapters)).
- **Another coding tool gets another module.** A new AI Coding Tool needs a new module of the Engineer Adapter, which
  turns the same policy into that tool's own settings and hook. The policy does not change.

## 3. The Hook

- **The hook sends each command to the API.** Before each command, the hook sends the command to Conductor's API with
  the session's token: the Engineer token or the TechLead token
  ([Security and Policy](security-and-policy.md#3-engineer-isolation-and-tokens)).
- **The Authenticator and the Authorizer answer.** The Authenticator checks the token and builds the Scope. The
  Authorizer answers allow, or deny with the `use` line of the rule.
- **The hook prints the `use` line.** On a deny, the hook prints the `use` line as the reason of the refusal. The coding
  tool shows the reason to the session, so the session calls the named tool next.
- **The hook waits 2 seconds at most.** When the API does not answer in time, the hook gives no answer, and the coding
  tool's settings decide. The deny rules of the settings still refuse each refused command.

## 4. The Owner's Override

- **The Owner grants an override in plain text.** Some refusals are right in general and wrong once. The Owner then
  writes one line, for example "the tech lead may push the vault to master once", and sends it with the `grant`
  Command from the Owner's own terminal. The Command holds the parts of the grant as fields, and keeps the Owner's
  line as written. The Owner edits no settings file.
- **Only the Owner Role grants.** The Authorizer refuses the `grant` Command for every other Role. The TechLead or an
  Engineer can ask the Owner for a grant.
- **One grant covers one Account and one rule.** A grant names the Account that it covers, the deny rule that it
  lifts, and the Card or the count of uses that it is for.
- **A grant ends at the first of four events.** The count of uses runs out. Its Card reaches Done. Its time limit
  (`write_grant_max_min`) passes. The Owner withdraws it.
- **The StateKeeper records each grant as a Fact.** The StateKeeper keeps a grant for a Card as a Fact of that Card,
  as every grant of [Security and Policy](security-and-policy.md#5-owner-steps-and-grants). It keeps a grant for a
  count, with no Card, as a Fact of the Account. It records each use of a grant as a Fact too.
- **The Authorizer reads the grant.** A deny rule with a live grant for the Account answers allow, and the Authorizer
  records the use.
- **The Adapter closes the one gap.** The deny rule of the settings would refuse a granted command. So the Adapter
  writes no deny rule for a command that has a live grant, and writes the deny rule again when the grant ends. The
  harness grant of `pull_request_approve_locked_files_on_grant` (harness#578) works the same way.

## 5. The Events

- **The hook call is also a session event.** The same API call tells Conductor that the session started a tool call.
  The API hands it to the EngineerState Sensor, which records it as a Fact
  ([Loop and State](loop-and-state.md)). The hook makes one call for the decision and the event.
- **The session's wrapper sends the exit and the token counts.** A process that crashes sends no hook. So the exit
  event and the token counts come from the wrapper that runs the session, not from the hook. The wrapper has its own
  design.
