# Credo's Module Dependencies Check Leaves Out Each List Module by One Pattern

## Context

Credo's `ModuleDependencies` check fails a module that uses more than 10 other modules
([ADR 0006](0006-code-simple-checks.md)). Three modules only hold a list of modules: `Conductor.Commands` and
`Conductor.Core` list what their Boundary exports, and `Conductor.Runtime.CommandModules` lists each Command module.
`.credo.exs` left them out one file name at a time, each with its own decision record
([ADR 0024](0024-two-owner-approvals.md) item 6, [CommandModules lists Commands](20261204204345-command-modules-lists-commands.md),
[code review never loops](20261204205500-code-review-never-loops.md)). Each new list module cost one more exception, and
CommandModules left out the Scope to stay under the limit
([the Engineer ends with its work](20261204162842-engineer-ends-with-its-work.md)). The Owner chose to keep the limit of
10, and to leave out every list module by one pattern (conductor#218).

## Decision

- **One pattern.** The check leaves out each file whose name ends in `_modules.ex`. A module that does real work never
  takes such a name. The pattern renames the fewest files: `command_modules.ex` already matched.
- **The two Boundary roots move.** `lib/conductor/commands.ex` becomes `lib/conductor/commands_modules.ex`, and
  `lib/conductor/core.ex` becomes `lib/conductor/core_modules.ex`. Their module names stay, since Boundary needs them.
- **The limit stays 10** for every other module. The 4 Phoenix modules stay left out by name.
- **CommandModules names the Scope again** in the spec of `run/3`, and checks its list with `Enum.sort/1`.
- **`Deploy.Decision` stays.** It holds the pure decisions of Deploy and their doctests: a job of its own.

This record replaces the three records above as the current rule. They stay as written.

## Alternatives

- **A `_list.ex` suffix or a `lists/` folder.** Rejected: it renames all three files.
- **A limit of 15.** Rejected by the Owner: the limit of 10 stays.

## Consequences

- A new Command adds one line to `CommandModules` and one to `Conductor.Commands`, and no line to `.credo.exs`.
- The file of `Conductor.Commands` and of `Conductor.Core` does not match its module name. Each moduledoc says why.
