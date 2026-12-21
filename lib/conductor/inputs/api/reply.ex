defmodule Conductor.Inputs.API.Reply do
  @moduledoc """
  The replies of the API, as JSON. Every request gets a reply that names what happened: a refusal or a request that
  did nothing names its error and its reason, and never answers 200 (conductor#97, Scenario 5).
  """

  import Plug.Conn

  @errors %{
    401 => "unauthenticated",
    403 => "forbidden",
    404 => "not_found",
    405 => "method_not_allowed",
    409 => "dropped",
    422 => "unprocessable",
    502 => "bad_gateway",
    503 => "unavailable"
  }

  @typedoc """
  The answer of one Command or Query, before a route sends it: its status and its body. A refusal's body names its
  error and its reason (`refusal/2`). The REST routes and the MCP route send the same answer (conductor#311).
  """
  @type answer :: {pos_integer(), map()}

  @doc "The answer that refuses a request with `status`, its error word and `reason`."
  @spec refusal(401 | 403 | 404 | 405 | 409 | 422 | 502 | 503, String.t()) :: answer()
  def refusal(status, reason), do: {status, %{error: Map.fetch!(@errors, status), reason: reason}}

  @doc """
  Sends the answer of `run` for the request: `run` takes the proved Scope, the name of the path and the params, as
  `CommandRoute.run/3` and `QueryRoute.run/3` do.
  """
  @spec run(Plug.Conn.t(), (Conductor.Scope.t(), String.t(), map() -> answer())) :: Plug.Conn.t()
  def run(%{path_params: %{"name" => name}} = conn, run),
    do: answer(conn, run.(conn.assigns.scope, name, conn.params))

  @doc "Sends `body` as JSON with `status`."
  @spec json(Plug.Conn.t(), pos_integer(), map()) :: Plug.Conn.t()
  def json(conn, status, body) do
    conn
    |> put_resp_content_type("application/json")
    |> send_resp(status, Jason.encode!(body))
  end

  @doc "Refuses the request with `status`, its error word and `reason`, and halts the plugs after it."
  @spec refuse(Plug.Conn.t(), 401 | 403 | 404 | 405 | 409 | 422 | 502 | 503, String.t()) ::
          Plug.Conn.t()
  def refuse(conn, status, reason), do: answer(conn, refusal(status, reason))

  # Sends `answer`: a refusal halts the plugs after it.
  defp answer(conn, {status, body}) when status >= 400, do: conn |> json(status, body) |> halt()
  defp answer(conn, {status, body}), do: json(conn, status, body)
end
