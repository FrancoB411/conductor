# 0020: The Tool Policy and the Owner's Override Are Rules of the Authorizer Policy

**Date:** Tue 2026-12-01

**Status:** accepted. A design only: the Engineer Adapter Card builds it after the walking skeleton.

## Context

`dendral/conductor#11` (moved from app-template#27 on the Owner's word, Sat 2026-11-28). That day the TechLead ran a
raw `git push origin master` three times. A deny rule refused it each time, and nothing named `scripts/push-note.sh`,
the allowed tool for that push. Only a skill named the tool, and the session never loaded that skill.

The TechLead hits these limits as often as an Engineer, so one policy must cover both Roles. Some refusals are right
in general and wrong once. The Owner must lift such a refusal in plain words, not by a settings edit.

The harness keeps these limits in a shell list (`SESSION_BOT_DENY`), apart from its permission policy. Conductor
already has one policy: the LetMe policy of the Authorizer ([0002](0002-scopes-and-authorizer.md)), and its grants are
Facts of the StateKeeper (`guides/architecture/security-and-policy.md`, section 5). Conductor has no list of refused
commands yet, so the design costs least now.

## Decision

The full design is `guides/architecture/tool-policy.md`.

1. **A refused command is a deny rule of the Authorizer policy, for the TechLead or the Engineer Role.** Each deny rule
   names `use`: the tool that does the job and how to call it, or why the policy refuses the command. The tool is an
   allow rule of the same policy. No second list exists.
2. **The command action allows each command that no deny rule refuses.** A session runs many commands, and a list of
   every allowed command would be long and always behind. The policy still denies the action by default to every other
   Role and to a session that the Authenticator cannot prove.
3. **The AI Coding Tool module of the Engineer Adapter turns the policy into the tool's settings and one hook.** The
   deny rules stay in the settings, so a broken hook still refuses the command. The hook asks the API before each
   command, and prints the `use` line on a deny. When the API does not answer in 2 seconds, the settings decide.
4. **The Owner's override is a grant.** The Owner sends one line of plain text with the `grant` Command. The grant names
   the Account, the deny rule, and the Card or the count. It ends when the count runs out, the Card reaches Done, the
   time limit passes, or the Owner withdraws it. The StateKeeper records it, and each use, as a Fact. The Adapter
   writes no settings deny rule for a command with a live grant (as harness#578 does).
5. **The hook call is also a session event.** The wrapper of the session, not the hook, sends the exit and the token
   counts, because a crashed process sends no hook.

## Alternatives

- **A separate manifest file of tools and the commands they replace** (harness#601 as filed). Rejected: it is a second
  list beside the policy, so a reader must read two places, and the two can disagree.
- **A list in the skills.** Rejected: a session that does not load the skill never sees the list. That is the failure
  of Sat 2026-11-28.
- **A settings edit for an override.** Rejected: nobody records who lifted the rule, for whom, and until when, and
  nothing writes the rule again afterwards.
- **A policy rule with a recorded grant** (chosen). One policy holds every rule. The grant is a Fact, so a restart
  keeps it, and the record shows each use.
- **The Owner's free text, read by an AI into a grant.** Rejected: a grant must name exact fields that the Authorizer
  checks. The Command keeps the Owner's line as written beside the fields.

## Consequences

- A refused command always names its tool, for the TechLead and for every Engineer.
- Every rule of what a session may run, and every override, lives in one policy and in the StateKeeper's Facts.
- A grant with no Card is a Fact of an Account. The StateKeeper saves the Facts of open Cards only today, so the
  build Card adds a store for the Facts of an Account.
- Each tool call of a session makes one API call. The hook's time limit bounds the wait.
- harness#601 applies the same design to the harness, rewritten from the guide.
