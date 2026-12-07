defmodule Conductor.Inputs.API.MCPRoute do
  @moduledoc """
  The MCP route of the API: `POST /api/mcp` (conductor#311). It serves each Command and Query that the caller's Role
  may send as an MCP tool (`Conductor.Inputs.API.Tools`), so the TechLead calls them as tools of its AI Coding Tool,
  and its prompt names no route, no token and no command line. The AI Session Adapter gives the TechLead's session
  this server (`Conductor.Adapters.AISession.ClaudeCode.Hook`). The Command `grant` and the Query `tech_lead_token` are
  no tools, even for the Owner, who may send both; `Conductor.Inputs.API.Tools` says why.

  It is a route like the others (guides/architecture/boundary.md, rules 1 and 2): `Conductor.Inputs.API.Pipeline`
  runs the Authenticator before it, and each tool call runs the route of its Command or Query
  (`CommandRoute.run/3`, `QueryRoute.run/3`), which asks the Authorizer with the proved Scope. The result of a tool is
  the answer of that route as JSON text; a refusal is a tool result with `isError`, which names the reason.

  It takes the JSON-RPC messages of the Streamable HTTP transport of MCP, one in each request, and answers each with
  one JSON reply: `initialize`, `ping`, `tools/list` and `tools/call`, and each notification with 202 and no body. It
  keeps no session and opens no event stream, so a `GET` gets 405 from the last route, as MCP allows. It holds no
  state: each request stands alone (docs/decisions/20261207163204-the-api-serves-mcp-itself.md).
  """

  alias Conductor.Inputs.API.CommandRoute
  alias Conductor.Inputs.API.QueryRoute
  alias Conductor.Inputs.API.Reply
  alias Conductor.Inputs.API.Tools

  # The versions of MCP that this route speaks; it answers the client's version when it is one of them.
  @versions ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"]

  @doc false
  @spec init(term()) :: term()
  def init(opts), do: opts

  @doc "Answers the JSON-RPC message of the request body for the proved Scope."
  @spec call(Plug.Conn.t(), term()) :: Plug.Conn.t()
  def call(conn, _opts) do
    case answer(conn.assigns.scope, conn.body_params) do
      :notification -> Plug.Conn.send_resp(conn, 202, "")
      reply -> Reply.json(conn, 200, Map.put(reply, "jsonrpc", "2.0"))
    end
  end

  defp answer(_scope, %{"method" => "notifications/" <> _event} = message)
       when not is_map_key(message, "id"),
       do: :notification

  defp answer(scope, %{"jsonrpc" => "2.0", "id" => id, "method" => method} = message) do
    case reply(scope, method, Map.get(message, "params") || %{}) do
      {:ok, result} -> %{"id" => id, "result" => result}
      {:error, code, text} -> %{"id" => id, "error" => %{"code" => code, "message" => text}}
    end
  end

  defp answer(_scope, _message),
    do: %{
      "id" => nil,
      "error" => %{
        "code" => -32_600,
        "message" =>
          "the body is no JSON-RPC 2.0 request: send one object with jsonrpc, id and method"
      }
    }

  defp reply(_scope, "initialize", params),
    do:
      {:ok,
       %{
         "protocolVersion" => version(params["protocolVersion"]),
         "capabilities" => %{"tools" => %{"listChanged" => false}},
         "serverInfo" => %{"name" => "conductor", "version" => version()}
       }}

  defp reply(_scope, "ping", _params), do: {:ok, %{}}

  defp reply(scope, "tools/list", _params),
    do: {:ok, %{"tools" => Enum.map(Tools.list(scope), &Tools.mcp/1)}}

  defp reply(scope, "tools/call", %{"name" => name} = params) when is_binary(name) do
    case Tools.find(scope, name) do
      nil -> {:error, -32_602, "no tool named #{name} for the Role #{scope.role}"}
      tool -> {:ok, result(run(scope, tool, arguments(params)))}
    end
  end

  defp reply(_scope, "tools/call", _params),
    do: {:error, -32_602, "tools/call needs the parameter name, the name of a tool"}

  defp reply(_scope, method, _params), do: {:error, -32_601, "no method named #{method}"}

  defp arguments(%{"arguments" => %{} = arguments}), do: arguments
  defp arguments(_params), do: %{}

  defp run(scope, %{kind: :command, name: name}, arguments),
    do: CommandRoute.run(scope, name, arguments)

  defp run(scope, %{kind: :query, name: name}, arguments),
    do: QueryRoute.run(scope, name, arguments)

  # The answer of the route as the text of the tool result; a refusal is an error of the tool, not of the protocol.
  defp result({status, body}),
    do: %{
      "content" => [%{"type" => "text", "text" => Jason.encode!(body)}],
      "isError" => status >= 400
    }

  defp version(asked) when asked in @versions, do: asked
  defp version(_asked), do: hd(@versions)

  defp version, do: to_string(Application.spec(:conductor, :vsn))
end
