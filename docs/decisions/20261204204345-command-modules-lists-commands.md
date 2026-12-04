# Credo's Module Dependencies Check Leaves Out CommandModules

## Context

Credo's `ModuleDependencies` check fails a module that uses more than 10 other modules
([ADR 0006](0006-code-simple-checks.md)). `Conductor.Runtime.CommandModules` maps each Command name to its Command
module, and it fails to compile when the map and `Conductor.Core.CommandNames` differ (conductor#64). Before
conductor#83 it named 9 Command modules and the list of names: 10 modules, the limit. conductor#83 adds two Commands,
`ShowState` and `ReportDelay`, so the module names 12. Each later Command adds one more.

## Decision

The check leaves out `lib/conductor/runtime/command_modules.ex`, as [ADR 0024](0024-two-owner-approvals.md) (item 6)
leaves out `lib/conductor/commands.ex`. Both files only list the Commands. Their job is one: to name each Command.

## Alternatives

- **One Command for the label and the Delay.** Rejected: it still passes the limit with the next Command, and one
  Command would do two jobs.
- **Find each module by its name at run time.** Rejected: a dynamic call hides the Commands from the compiler and from
  the `NoDynamicCall` check.

## Consequences

- A new Command adds one line to CommandModules, and the check stays quiet.
- The check still counts the Commands themselves, the CommandPicker and the EventBus.
