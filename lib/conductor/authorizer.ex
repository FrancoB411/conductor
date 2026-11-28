defmodule Conductor.Authorizer do
  @moduledoc """
  Authorizes each Command (guides/architecture/modules.md, section 8). Any group may call it.

  The Authorizer calls nothing in Conductor.
  """

  use Conductor.Boundaries.Declare,
    top_level?: true,
    deps: [{Conductor, :compile}],
    exports: []
end
