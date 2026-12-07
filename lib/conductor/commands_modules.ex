defmodule Conductor.Commands do
  @moduledoc """
  One module for each Command. A Command acts on the OutsideWorld only through an Adapter
  (guides/architecture/modules.md, section 3; guides/architecture/boundary.md, rule 5).

  The Commands may call the Adapters, the Authorizer and the Scope, and the pure functions that Core exports: the
  Command of the code review judges the Reviewer's answer with `Conductor.Core.CodeReview` (conductor#165). They may
  call the root's `Conductor.ShortcutTags` too: the search for the shortcut tags that a Card fixes reads the tags of a
  commit with it (conductor#198). They read `Conductor.Turns` to wait for the end of a turn of a session (conductor#121).

  Its file name ends in `_modules.ex`, since its only job is to list modules: Credo's `ModuleDependencies` check
  leaves it out (docs/decisions/20261205042011-list-modules-by-one-pattern.md).

  It exports each Command module. `Conductor.CommandFiles` reads them from `lib/conductor/commands/` when this module
  compiles, so a new Command edits no list here (conductor#249).
  """

  use Conductor.CommandFiles, [:exports]

  use Conductor.Boundaries.Declare,
    top_level?: true,
    deps: [
      Conductor,
      Conductor.Adapters,
      Conductor.Authorizer,
      Conductor.Core,
      Conductor.Scope,
      Conductor.Turns
    ],
    # The last part of the module name of each Command, read from lib/conductor/commands/ (conductor#249).
    exports: @command_exports
end
