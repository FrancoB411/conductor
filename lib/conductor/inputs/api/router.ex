defmodule Conductor.Inputs.API.Router do
  @moduledoc """
  Every way into Conductor for a Role or an outside system: each Command, Query and webhook has its route here, and
  only here (guides/architecture/boundary.md, rules 1 and 2). `ConductorWeb.Router` forwards `/api` to it.

  Each route needs a proven caller: the Authenticator runs first (401), then the route asks the Authorizer (403). The
  four kinds have their own method and path: `GET /api/queries/<name>`, `POST /api/commands/<name>`,
  `POST /api/hooks/<name>` (the hooks of a session's AI coding tool, conductor#72) and `POST /api/webhooks/gitea`.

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
    # The end of an Engineer session (conductor#117), before the other hooks.
    post "/hooks/session_end", SessionEndRoute, []
    # A refusal by the AI Coding Tool's own guard (conductor#222), before the other hooks.
    post "/hooks/permission_denied", PermissionDeniedRoute, []
    post "/hooks/:name", HookRoute, []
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
