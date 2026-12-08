defmodule Conductor.Test.MCPCalls do
  @moduledoc """
  The MCP requests of the feature tests (conductor#325, conductor#336): one JSON-RPC message to the real Endpoint's MCP
  route, as the TechLead's AI Coding Tool sends it, so the Authenticator and the Authorizer see each call.
  """

  # Its own top-level boundary: only the tests call it.
  use Conductor.Boundaries.Declare,
    top_level?: true,
    deps: [{Conductor, :compile}, ConductorWeb],
    exports: []

  import Phoenix.ConnTest
  import Plug.Conn, only: [put_req_header: 3]

  @endpoint ConductorWeb.Endpoint

  @doc "The reply of the MCP route to the message `method` with `params`, from the caller of `conn`."
  @spec mcp(Plug.Conn.t(), String.t(), map()) :: Plug.Conn.t()
  def mcp(conn, method, params) do
    conn
    |> put_req_header("content-type", "application/json")
    |> post("/api/mcp", Jason.encode!(%{jsonrpc: "2.0", id: 1, method: method, params: params}))
  end

  @doc "The result of the call of the tool `name` with `arguments`, from the caller of `conn`."
  @spec call_tool(Plug.Conn.t(), String.t(), map()) :: map()
  def call_tool(conn, name, arguments),
    do: json_response(mcp(conn, "tools/call", %{name: name, arguments: arguments}), 200)["result"]
end
