defmodule Conductor.Inputs.API.Router do
  @moduledoc """
  Every way into Conductor for a Role or an outside system: each Command, Query and webhook has its route here, and
  only here (guides/architecture/boundary.md, rules 1 and 2). `ConductorWeb.Router` forwards `/api` to it.

  Each route needs a proven caller: the Authenticator runs first (401), then the route asks the Authorizer (403). The
  four kinds have their own method and path: `GET /api/queries/<name>`, `POST /api/commands/<name>`,
  `POST /api/hooks/<name>` (the hooks of a session's AI coding tool, conductor#72) and `POST /api/webhooks/gitea`.

  Its file name ends in `_modules.ex`, since its only job is to list the route modules: Credo's `ModuleDependencies`
  check leaves it out (docs/decisions/20261205042011-list-modules-by-one-pattern.md), so a new route adds no
  exception to `.credo.exs` (conductor#222).
  """

  use Phoenix.Router, helpers: false

  import Phoenix.Controller, only: [accepts: 2]

  pipeline :api do
    plug :accepts, ["json"]
  end

  # The Authenticator proves the Role of each Command and Query.
  pipeline :role do
    plug Conductor.Inputs.API.Authenticator, :role
  end

  # The Authenticator proves the signature of each webhook of Gitea.
  pipeline :gitea do
    plug Conductor.Inputs.API.Authenticator, :gitea
  end

  scope "/", Conductor.Inputs.API do
    pipe_through [:api, :role]

    get "/queries/:name", QueryRoute, []
    post "/commands/:name", CommandRoute, []
    # The end of an Engineer session (conductor#117), before the other hooks.
    post "/hooks/session_end", SessionEndRoute, []
    # A refusal by the AI Coding Tool's own guard (conductor#222), before the other hooks.
    post "/hooks/permission_denied", PermissionDeniedRoute, []
    post "/hooks/:name", HookRoute, []
  end

  scope "/webhooks", Conductor.Inputs.API do
    pipe_through [:api, :gitea]

    post "/gitea", GiteaWebhook, []
  end

  # The last route: a wrong path or method gets 404 or 405 with a reason, after the Authenticator.
  scope "/", Conductor.Inputs.API do
    pipe_through [:api, :role]

    match :*, "/*path", NoRoute, []
  end
end
