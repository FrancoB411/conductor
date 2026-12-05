# The TechLead's Tool Policy Refuses a Long Command in the Foreground

## Context

The TechLead ran `make start` in the foreground, and the Owner got no answer until it ended (conductor#225). A
written rule, "stay responsive", did not stop it: the TechLead read the rule once at start. The tool policy refused
commands by Role and by command only ([ADR 0020](0020-tool-policy.md), [ADR 0034](0034-tool-policy-build.md)). It had
no rule for one Role only, and no rule on how a command runs.

## Decision

The Owner approved the move of conductor#225 into Build, with this design:

- **A deny rule for one Role.** The action `:run_command` of the Authorizer policy names
  `deny refused_by: :long_command_in_foreground, role: :tech_lead`. A deny rule that names `role:` refuses that Role
  only. The Authorizer reads the Roles of each rule from the policy, so the policy stays the one list.
- **A rule on how the command runs.** The rule refuses a Bash call whose command starts with a long command (for
  example `make start`, `mix test`, `mix precommit`, `mix release`) when its `run_in_background` field is not true.
  The hook already sends the whole tool input, so the hook does not change.
- **The `use` line names the background form:** the same command with `run_in_background: true`.
- **Only the hook refuses it.** Claude Code's permission patterns cannot read `run_in_background`, so the rule writes
  no deny rule into the settings. When the hook breaks, the command runs in the foreground, as before this rule.
- **The Owner can grant it.** A grant line whose words name "foreground" lifts the rule, for example "the tech lead
  may run mix test in the foreground once".

## Consequences

- The TechLead runs each long command in the background, and answers the Owner while it runs.
- The list of long commands is a fixed list. A long command that is not on the list still runs in the foreground. A
  time limit that Conductor measures as the command runs is out of scope.
- An Engineer's session gets no such rule: its waits are conductor#121.
