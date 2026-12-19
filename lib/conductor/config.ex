defmodule Conductor.Config do
  @moduledoc """
  Loads the lifecycle rules and holds the settings that the Owner saves (guides/architecture/modules.md, section 4).

  Config may call Core, the Authorizer and the Scope.
  """

  use Conductor.Boundaries.Declare,
    top_level?: true,
    deps: [{Conductor, :compile}, Conductor.Core, Conductor.Authorizer, Conductor.Scope],
    exports: []
end
