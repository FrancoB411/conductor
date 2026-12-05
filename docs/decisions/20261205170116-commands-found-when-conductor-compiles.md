# Conductor Finds Each Command's Name and Module When It Compiles

## Context

Before conductor#249, a new Command edited four shared lists: the names of `Conductor.Core.CommandNames`, the map of
`Conductor.Runtime.CommandModules`, the Boundary `exports` of `Conductor.Commands`, and a `params/2` clause of
`Conductor.Runtime.ObanUniqueJob`. So two Cards that each added a Command could not run at the same time: from
2026-11-25, `oban_unique_job.ex` changed 18 times. The Owner approved a systemic fix (Sat 2026-12-05). The guarantee
of conductor#64 stays: a Command name with no module, or a Command module with no name, fails the build
([0023](0023-commandpicker-laws-with-lynx.md)).

## Decision

- **Each Command module declares itself.** `use Conductor.Command, name: :<name>` names the Command. The options
  `params` and `optional` map each job arg to a param of `run/2`, and `run_off_board: true` spares a job when its Card
  leaves the Board (the Stop Command). The mark makes one static `__params__/1` clause for each shape.
- **`Conductor.CommandFiles` reads the source.** When a module compiles, the macro reads each file of
  `lib/conductor/commands/` as data, with `Code.string_to_quoted!/2`, and takes the module name and the `use` options.
  `CommandNames` takes the names, `Conductor.Commands` its exports, and `CommandModules` one `run/3` clause for each
  module. Core may not depend on the Commands, and the source is no module dependency.
- **The callers compile again when the folder changes.** Each file is an `@external_resource`, and
  `__mix_recompile__?/0` compares the list of files.
- **The build still fails.** `use Conductor.Command` with no name raises and names the module; a file with no name
  raises and names the module; two modules of one name raise and name it; `CommandNames.name!/1` raises and names a
  Command name that no module declares.

## Alternatives

- **The name from the file name.** Rejected: the module name would come from `Module.concat/2`, which the
  `NoDynamicCall` check refuses, and a module would not declare its own name.
- **A lookup of the module by its name at run time.** Rejected, as before
  ([CommandModules lists Commands](20261204204345-command-modules-lists-commands.md)): it hides the Commands from the
  `boundary` compiler.
- **A `params/1` callback in each Command module.** Rejected: `Conductor.Check.ScopeFirst` fails each public function
  of a Command that does not take the Scope first, and a declared map keeps that rule whole.

## Consequences

- A new Command is one new file in `lib/conductor/commands/`. It edits no line of `CommandNames`, `CommandModules`,
  `Conductor.Commands` or `ObanUniqueJob`. This replaces the consequence of
  [List modules by one pattern](20261205042011-list-modules-by-one-pattern.md) that a new Command adds one line to
  each list module.
- The CommandPicker still names each Command it picks, and the Authorizer policy and the API route still name each
  Command: Cards that add Commands can still overlap there.
- `test/features/conductor_249_test.exs` fails when a shared Command file names a single Command.
