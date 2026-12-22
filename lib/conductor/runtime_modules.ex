defmodule Conductor.Runtime do
  @moduledoc """
  The processes that run Core and keep the state: the StateKeeper, the EventBus, Telemetry, Storage, Deploy and Jobs
  (guides/architecture/modules.md, section 6).

  Runtime may call Core, Config, the Commands, the Authorizer and the Scope, and `Conductor.Turns`, whose table the
  StateKeeper writes (conductor#121). Runtime exports no `Storage.Repo`, so no other group calls `Repo`
  (guides/architecture/boundary.md, rule 11).

  Its file name ends in `_modules.ex`, since its only job is to list modules: Credo's `ModuleDependencies` check
  leaves it out (docs/decisions/20261205042011-list-modules-by-one-pattern.md).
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
    exports: [
      StateKeeper,
      StateKeeper.Stops,
      EventBus,
      Poller,
      LoginWatch,
      # The application starts it before Oban (conductor#696).
      ObanUniqueJob.PutBack
    ]
end
