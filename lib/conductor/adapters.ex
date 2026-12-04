defmodule Conductor.Adapters do
  @moduledoc """
  The only modules that talk to outside tools (guides/architecture/modules.md, section 7).

  The Adapters call nothing in Conductor but the Authorizer, the Scope and the Prompts. The Card that builds an Adapter declares it
  as a sub-boundary with no deps on other Adapters, so no Adapter calls another Adapter.
  """

  use Conductor.Boundaries.Declare,
    top_level?: true,
    deps: [
      {Conductor, :compile},
      Conductor.Authorizer,
      Conductor.Prompts,
      Conductor.Scope,
      Conductor.Tokens
    ],
    exports: [GitHost, Engineer, Reviewer, Shell]
end
