defmodule Conductor.Inputs.API.NoRoute do
  @moduledoc """
  The last route of the API, after the Authenticator: a path that no route holds answers 404, and a known path with
  the wrong method answers 405. Each reply names the path, the method and the routes of the API, so no request under
  `/api` gets Phoenix's page with no reason (conductor#97).
  """

  alias Conductor.Inputs.API.Reply

  @routes "GET /api/queries/<name>, POST /api/commands/<name>, POST /api/mcp, POST /api/hooks/<name>, " <>
            "POST /api/webhooks/gitea"

  @doc false
  @spec init(term()) :: term()
  def init(opts), do: opts

  @doc """
  Refuses the request with 405 for a known path, else 404; each names the routes of the API. The path is after
  `/api`, as `ConductorWeb.Router` forwards it.
  """
  @spec call(Plug.Conn.t(), term()) :: Plug.Conn.t()
  def call(conn, _opts) do
    case allowed(conn.path_info) do
      nil ->
        Reply.refuse(conn, 404, "no route #{request(conn)}: the API has #{@routes}")

      method ->
        Reply.refuse(conn, 405, "#{request(conn)} needs the method #{method}")
    end
  end

  defp allowed(["queries", _name]), do: "GET"
  defp allowed(["commands", _name]), do: "POST"
  defp allowed(["mcp"]), do: "POST"
  defp allowed(["hooks", _name]), do: "POST"
  defp allowed(["webhooks", "gitea"]), do: "POST"
  defp allowed(_path), do: nil

  defp request(conn), do: "#{conn.method} #{conn.request_path}"
end
