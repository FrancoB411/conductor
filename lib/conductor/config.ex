defmodule Conductor.Config do
  @moduledoc """
  The Config boundary (guides/architecture/modules.md, section 4). It holds no code: the Transition and Check modules of
  `Conductor.Core.Lifecycle` are the lifecycle rules, and `Conductor.Runtime.StateKeeper.Settings` saves each Setting.

  Config may call Core, the Authorizer and the Scope.
  """

  use Conductor.Boundaries.Declare,
    top_level?: true,
    deps: [{Conductor, :compile}, Conductor.Core, Conductor.Authorizer, Conductor.Scope],
    exports: []
end
