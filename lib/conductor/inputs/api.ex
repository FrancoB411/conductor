defmodule Conductor.Inputs.API do
  @moduledoc """
  The API: the one door of Conductor for Commands, Queries and webhooks (guides/architecture/boundary.md;
  docs/decisions/0029-api-and-authenticator.md). `API.Router` holds every route. The Authenticator
  (`API.Authenticator`) proves who sent each request, a Query (`API.QueryRoute`) or a Command (`API.CommandRoute`)
  asks the Authorizer, and a webhook (`API.GiteaWebhook`) hands its Card to the Board Sensor. The MCP route
  (`API.MCPRoute`, conductor#311) serves the same Commands and Queries as tools of a session, each with the text of its
  prompt file, which `Conductor.Inputs.SessionStart` reads (`API.Tools`).

  The API is its own top-level boundary inside the Inputs: the pages call only its router, and it calls the Sensors
  of the Inputs, the StateKeeper and the EventBus of Runtime, the Authorizer, the Scope and the Tokens.
  """

  use Conductor.Boundaries.Declare,
    top_level?: true,
    deps: [
      {Conductor, :compile},
      Conductor.Inputs,
      Conductor.Runtime,
      Conductor.Authorizer,
      Conductor.Scope,
      Conductor.Tokens
    ],
    exports: [Router, Authenticator.LinuxUser, SettingsJob]
end
