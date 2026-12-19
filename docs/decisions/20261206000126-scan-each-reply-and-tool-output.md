# A Hook Scans Each Reply and Each Tool Output Before the Owner Sees It

**Status:** accepted. The Owner approved the design in
[card 226: A reply to the Owner never holds a session path or a secret pattern, because a hook refuses it before it is sent](https://git.dendral.net/dendral/conductor/issues/226)
("approve 226", Sat 2026-12-05), and the reply rules of Part 2 ("yes", Sat 2026-12-05). The Engineer of card 226
chose items 3 to 7, against the alternatives below. The Owner checks them at the pull request review.

## Context

A written rule ("never print a secret") broke again and again: a token printed, a secret in a subagent's output, a
wrong path handed to the Owner. Each leaked secret costs the Owner a rotation. The harness kept the Owner's reply
rules with a Stop hook script (`reply-gate.sh`), which goes away with the harness.

## Decision

1. **A Stop hook refuses a reply, and a PostToolUse hook flags a tool output.** Each one finds a secret form of the
   secret redaction of the core helpers, or a session path, and names the form, never the value. The Adapter writes
   both hooks into the settings of the TechLead and of each Engineer.
2. **The TechLead's Stop hook also keeps the reply rules of the harness:** a time not in Eastern, a cleanup by hand
   asked of the Owner, a command that the session's own settings allow, and a Card number with no title. It refuses
   once per turn: a reply written again after a refusal passes.
3. **The scan runs in the API, not in the hook script.** The hook script of the tool policy sends the hook input, as
   for each other hook, and prints a refusal as it is. The alternative, a second script with its own patterns, would
   hold a second copy of the patterns, and card 227 allows no new shell script. Like the tool policy, the scan fails
   open: when the API does not answer, the reply passes.
4. **A session path is the home folder of the Linux user that runs Conductor and its sessions**, which
   `config/runtime.exs` reads from `HOME`. The alternative, the literal `/home/dendral-session` in code, is an
   identity in code ([configuration.md](https://git.dendral.net/dendral/guides/src/branch/master/configuration.md#when-you-add-a-setting)).
5. **The PostToolUse hook answers with `decision: block` and a reason.** The tool call ran already; the reason tells
   the session what it must not show. The alternative, extra context only, reads as a hint, not a rule.
6. **The scan of a tool output reads its string values, not its JSON.** A JSON key of the output's own form, such as
   `input_tokens`, is no secret name.
7. **A Bearer or Basic credential needs a digit or a sign inside it.** So the prose "Basic tests pass." holds none. A
   real token holds a digit or a sign; the redaction of a build log changes the same way.

## Consequences

- A reply that holds a secret or a session path never reaches the Owner on the first try: the session writes it
  again. An Engineer's reply with a full path also gets one rewrite.
- A tool output that holds a secret form gets a note to the session. A false match costs one note, never a refusal
  of the tool call.
- The allowlist rule reads `permissions.allow` of the TechLead's settings files. While those files allow no Bash
  command, the rule finds nothing.
