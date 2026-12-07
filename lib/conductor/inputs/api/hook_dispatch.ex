defmodule Conductor.Inputs.API.HookDispatch do
  @moduledoc """
  The route of each hook of a session's AI Coding Tool, `POST /api/hooks/<name>`: it hands the request to the route
  of its name. The end of an Engineer session (conductor#117) and a refusal by the AI Coding Tool's own guard
  (conductor#222) have routes of their own; `Conductor.Inputs.API.HookRoute` takes every other name. So the Router
  names one module for the hooks, and stays under the limit of 10 dependencies of guides/architecture/changing-code.md
  (conductor#311).
  """

  alias Conductor.Inputs.API.HookRoute
  alias Conductor.Inputs.API.PermissionDeniedRoute
  alias Conductor.Inputs.API.SessionEndRoute

  @doc false
  @spec init(term()) :: term()
  def init(opts), do: opts

  @doc "Hands the hook that the path names to its route."
  @spec call(Plug.Conn.t(), term()) :: Plug.Conn.t()
  def call(%{path_params: %{"name" => "session_end"}} = conn, opts),
    do: SessionEndRoute.call(conn, opts)

  def call(%{path_params: %{"name" => "permission_denied"}} = conn, opts),
    do: PermissionDeniedRoute.call(conn, opts)

  def call(conn, opts), do: HookRoute.call(conn, opts)
end
