defmodule Conductor.Adapters do
  @moduledoc """
  The only modules that talk to outside tools (guides/architecture/modules.md, section 7).

  The Adapters call nothing in Conductor but the Authorizer, the Scope and the Prompts. The Card that builds an Adapter declares it
  as a sub-boundary with no deps on other Adapters, so no Adapter calls another Adapter. One exception: the AI Session
  Adapter reads the skills of dendral/guides through the GitHost Adapter (`AISession.ClaudeCode.Skills`, conductor#624).

  Its file name ends in `_modules.ex`, since its only job is to list modules: Credo's `ModuleDependencies` check
  leaves it out (docs/decisions/20261205042011-list-modules-by-one-pattern.md). The Activepieces Adapter took its
  exports past the limit of 10 (conductor#207).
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
    exports: [Activepieces, GitHost, AISession, MetricsStore, Reviewer, Shell]
end
