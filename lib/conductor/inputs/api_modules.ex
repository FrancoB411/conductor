defmodule Conductor.Inputs.API do
  @moduledoc """
  The API: the one door of Conductor for Commands, Queries and webhooks (guides/architecture/boundary.md;
  docs/decisions/0029-api-and-authenticator.md). `API.Router` holds every route. The Authenticator
  (`API.Authenticator`) proves who sent each request, a Query (`API.QueryRoute`) or a Command (`API.CommandRoute`)
  asks the Authorizer, and a webhook (`API.GiteaWebhook`) hands its Card to the Board Sensor. The MCP route
  (`API.MCPRoute`, conductor#311) serves the same Commands and Queries as tools of a session, each with the text of its
  prompt file, which `Conductor.Inputs.SessionStart` reads (`API.Tools`).

  The API is its own top-level boundary inside the Inputs: the pages call its router, and the Progress page calls the
  Queries it shows with the Owner's Scope of `Authenticator.page_scope/0` (conductor#182). It calls the Sensors
  of the Inputs, the StateKeeper and the EventBus of Runtime, the Authorizer, the Scope and the Tokens. It calls no
  module of the Core: it reads the Board columns from `Conductor.Core.CommandPicker.columns/2` only when it compiles,
  into a module attribute (conductor#587).

  Its file name ends in `_modules.ex`, since its only job is to list modules: Credo's `ModuleDependencies` check
  leaves it out (docs/decisions/20261205042011-list-modules-by-one-pattern.md).
  """

  use Conductor.Boundaries.Declare,
    top_level?: true,
    deps: [
      {Conductor, :compile},
      {Conductor.Core, :compile},
      Conductor.Inputs,
      Conductor.Runtime,
      Conductor.Authorizer,
      Conductor.Scope,
      Conductor.Tokens
    ],
    exports: [
      Router,
      Authenticator,
      Authenticator.LinuxUser,
      SettingsJob,
      Queries.ToDo,
      Queries.Performance,
      Queries.ActionLog,
      Queries.Lanes,
      Queries.Controls,
      Queries.Roadmap
    ]
end
