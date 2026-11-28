defmodule Conductor do
  @moduledoc """
  The root boundary. It holds the modules from the app template (`Mailer`, `Release`, `ExampleClient`) until a Card
  moves each of them into its group.

  The root boundary also exports `Boundaries.Declare`, the macro with which each group of
  guides/architecture/modules.md declares its own top-level boundary, and the markers `Command` and `Query` (`use
  Conductor.Command`, `use Conductor.Query`), which the Credo check `Conductor.Check.ScopeFirst` finds. Each group lists
  `{Conductor, :compile}` in its deps: the group uses the macros at compile time, and calls nothing here at run time.
  """

  use Conductor.Boundaries.Declare,
    top_level?: true,
    deps: [],
    exports: [Boundaries.Declare, Command, Query]
end
