defmodule Conductor.Inputs.API.Router do
  @moduledoc """
  Every way into Conductor for a Role or an outside system: each Command, Query and webhook has its route here, and
  only here (guides/architecture/boundary.md, rules 1 and 2). `ConductorWeb.Router` forwards `/api` to it.

  Each route needs a proven caller: the Authenticator runs first (401), then the route asks the Authorizer (403). The
  four kinds have their own method and path: `GET /api/queries/<name>`, `POST /api/commands/<name>`,
  `POST /api/hooks/<name>` (the hooks of a session's AI coding tool, conductor#72) and `POST /api/webhooks/gitea`.
  `POST /api/mcp` serves the same Commands and Queries as MCP tools of a session (conductor#311).

  `Conductor.Inputs.API.Pipeline` runs before each route: it takes only JSON and runs the Authenticator.
  """

  use Phoenix.Router, helpers: false

  alias Conductor.Inputs.API.Pipeline

  # The Authenticator proves the Role of each Command, Query and hook.
  pipeline :role do
    plug Pipeline, :role
  end

  # The Authenticator proves the signature of each webhook of Gitea.
  pipeline :gitea do
    plug Pipeline, :gitea
  end

  scope "/", Conductor.Inputs.API do
    pipe_through :role

    get "/queries/:name", QueryRoute, []
    post "/commands/:name", CommandRoute, []
    # The Commands and Queries as MCP tools, for the AI Coding Tool of a session (conductor#311).
    post "/mcp", MCPRoute, []
    # Each hook goes to the route of its name (conductor#117, conductor#222).
    post "/hooks/:name", HookDispatch, []
  end

  scope "/webhooks", Conductor.Inputs.API do
    pipe_through :gitea

    post "/gitea", GiteaWebhook, []
  end

  # The last route: a wrong path or method gets 404 or 405 with a reason, after the Authenticator.
  scope "/", Conductor.Inputs.API do
    pipe_through :role

    match :*, "/*path", NoRoute, []
  end
end
