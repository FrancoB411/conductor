defmodule Conductor.Runtime do
  @moduledoc """
  The processes that run Core and keep the state: the StateKeeper, the EventBus, Telemetry, Storage, Deploy and Jobs
  (guides/architecture/modules.md, section 6).

  Runtime may call Core, Config, the Commands, the Authorizer and the Scope. Runtime exports no `Storage.Repo`, so no other
  group calls `Repo` (guides/architecture/boundary.md, rule 11).
  """

  use Conductor.Boundaries.Declare,
    top_level?: true,
    deps: [
      {Conductor, :compile},
      Conductor.Core,
      Conductor.Config,
      Conductor.Commands,
      Conductor.Authorizer,
      Conductor.Scope,
      Conductor.Turns
    ],
    exports: [StateKeeper, EventBus, Poller]
end
