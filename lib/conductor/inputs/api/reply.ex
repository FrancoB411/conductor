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

  @doc "Sends `body` as JSON with `status`."
  @spec json(Plug.Conn.t(), pos_integer(), map()) :: Plug.Conn.t()
  def json(conn, status, body) do
    conn
    |> put_resp_content_type("application/json")
    |> send_resp(status, Jason.encode!(body))
  end

  @doc "Refuses the request with `status`, its error word and `reason`, and halts the plugs after it."
  @spec refuse(Plug.Conn.t(), 401 | 403 | 404 | 405 | 409 | 422 | 502, String.t()) ::
          Plug.Conn.t()
  def refuse(conn, status, reason) do
    conn
    |> json(status, %{error: Map.fetch!(@errors, status), reason: reason})
    |> halt()
  end
end
