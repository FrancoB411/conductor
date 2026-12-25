defmodule Conductor.Inputs.API.MCPRouteTest do
  # conductor#311: the MCP route of the API lists exactly the Commands and Queries that the Authorizer allows the
  # caller's Role, and answers the messages of MCP that the scenarios do not reach.
  # Not async: the StateKeeper is a named process.
  use ExUnit.Case, async: false
  import Phoenix.ConnTest
  import Plug.Conn
  import Conductor.Test.APIRequests, only: [as: 3, card_in: 1]

  alias Conductor.Authorizer
  alias Conductor.Core.CommandNames
  alias Conductor.Inputs.API.Tools
  alias Conductor.Scope
  alias Conductor.Test.LinuxUserHeader
  alias Conductor.Test.TokenFiles
  alias Conductor.Tokens

  @endpoint ConductorWeb.Endpoint

  # Each Command and Query of the API, with its Authorizer action. `grant` and `tech_lead_token` are no tools.
  @api %{
    "start_engineer" => :start_engineer,
    "put_in_draft" => :put_in_draft,
    "link_blocker" => :link_blocker,
    "unlink_blocker" => :unlink_blocker,
    "move_into_build" => :move_into_build,
    "approve_merge" => :approve_merge,
    "restart_engineer" => :restart_engineer,
    "restart_tech_lead" => :restart_tech_lead,
    "run_check_again" => :run_check_again,
    "set_setting" => :set_setting,
    "who_am_i" => :who_am_i,
    "to_do" => :read_to_do,
    "refactor_list" => :read_refactor_list,
    "card" => :read_card,
    "ci_log" => :read_ci_log,
    "action_log" => :read_action_log,
    "punch_list" => :read_punch_list,
    "measures" => :read_measures,
    "refusals" => :read_refusals
  }

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    :ok = Conductor.Test.APIRequests.clock_fact()

    callers = %{
      owner: {LinuxUserHeader.owner(), nil},
      tech_lead: {LinuxUserHeader.conductor(), Tokens.tech_lead()}
    }

    Map.new(callers, fn {role, {user, token}} -> {role, as(build_conn(), user, token)} end)
  end

  defp mcp(conn, message) do
    conn
    |> put_req_header("content-type", "application/json")
    |> post("/api/mcp", Jason.encode!(message))
  end

  defp request(conn, method, params \\ %{}),
    do: json_response(mcp(conn, %{jsonrpc: "2.0", id: 7, method: method, params: params}), 200)

  defp names(conn),
    do: for(tool <- request(conn, "tools/list")["result"]["tools"], do: tool["name"])

  test "the tools are each Command and Query of the API but grant and tech_lead_token" do
    # The Owner may do every action, so the Owner gets every tool.
    all = Tools.list(Scope.for_account(LinuxUserHeader.owner(), :owner))
    assert Enum.sort(Enum.map(all, & &1.name)) == Enum.sort(Map.keys(@api))
    for tool <- all, do: assert(@api[tool.name] == tool.action)

    # Each Command tool but run_check_again and set_setting, Facts, names a Command module.
    for %{kind: :command, name: name} <- all,
        name not in ["run_check_again", "set_setting"],
        do: assert(String.to_existing_atom(name) in CommandNames.all())
  end

  test "each Role gets exactly the tools whose action the Authorizer allows it", %{
    owner: owner,
    tech_lead: tech_lead
  } do
    card = card_in("Build")
    engineer = as(build_conn(), LinuxUserHeader.card_user(card), TokenFiles.engineer(card))

    for {conn, scope} <- [
          {owner, Scope.for_account(LinuxUserHeader.owner(), :owner)},
          {tech_lead, Scope.for_account(Scope.tech_lead_account(), :tech_lead)},
          {engineer, Scope.for_engineer(card)}
        ] do
      # An Engineer gets the tools of its own Card (conductor#341).
      allowed =
        for {name, action} <- @api,
            Authorizer.authorize(scope, action, scope.card) == :ok,
            do: name

      assert Enum.sort(names(conn)) == Enum.sort(allowed)
    end

    assert Enum.sort(names(tech_lead)) ==
             ~w(action_log approve_merge card ci_log link_blocker measures move_into_build punch_list put_in_draft refactor_list
                refusals restart_engineer restart_tech_lead run_check_again set_setting to_do unlink_blocker who_am_i)

    assert Enum.sort(names(engineer)) == ~w(card ci_log who_am_i)
  end

  test "each tool names its arguments, and the needed ones", %{tech_lead: tech_lead} do
    tools = Map.new(request(tech_lead, "tools/list")["result"]["tools"], &{&1["name"], &1})

    assert %{"required" => ["card", "check"], "properties" => %{"check" => %{"type" => "string"}}} =
             tools["run_check_again"]["inputSchema"]

    assert %{"required" => [], "properties" => properties} =
             tools["restart_tech_lead"]["inputSchema"]

    assert Enum.sort(Map.keys(properties)) == ~w(handoff model tool)
    refute tools["put_in_draft"]["description"] =~ "/api/"
  end

  test "the route answers initialize, ping and each notification", %{tech_lead: tech_lead} do
    assert %{"id" => 7, "jsonrpc" => "2.0", "result" => result} =
             request(tech_lead, "initialize", %{protocolVersion: "2025-06-18"})

    assert %{
             "protocolVersion" => "2025-06-18",
             "capabilities" => %{"tools" => %{}},
             "serverInfo" => %{"name" => "conductor"}
           } = result

    assert request(tech_lead, "initialize", %{protocolVersion: "1999-01-01"})["result"][
             "protocolVersion"
           ] == "2025-11-25"

    assert request(tech_lead, "ping")["result"] == %{}

    reply = mcp(tech_lead, %{jsonrpc: "2.0", method: "notifications/initialized"})
    assert reply.status == 202 and reply.resp_body == ""
  end

  test "a refused call is a tool error that names the reason", %{tech_lead: tech_lead} do
    card = card_in("Draft")

    assert %{"isError" => true, "content" => [%{"text" => text}]} =
             request(tech_lead, "tools/call", %{
               name: "restart_engineer",
               arguments: %{card: card}
             })[
               "result"
             ]

    assert Jason.decode!(text)["reason"] =~ "in neither Build nor Review"

    assert %{"isError" => true, "content" => [%{"text" => text}]} =
             request(tech_lead, "tools/call", %{name: "run_check_again", arguments: %{}})[
               "result"
             ]

    assert Jason.decode!(text)["error"] == "unprocessable"
  end

  test "a tool that the Role may not call, a method of no MCP and a body of no JSON-RPC get an error",
       %{
         tech_lead: tech_lead
       } do
    assert %{"error" => %{"code" => -32_602, "message" => message}} =
             request(tech_lead, "tools/call", %{name: "start_engineer", arguments: %{card: "a#1"}})

    assert message == "no tool named start_engineer for the Role tech_lead"

    assert %{"error" => %{"code" => -32_602}} =
             request(tech_lead, "tools/call", %{name: "grant", arguments: %{line: "grant all"}})

    assert %{"error" => %{"code" => -32_602, "message" => message}} =
             request(tech_lead, "tools/call", %{arguments: %{}})

    assert message =~ "needs the parameter name"
    assert %{"error" => %{"code" => -32_601}} = request(tech_lead, "resources/list")
    assert %{"error" => %{"code" => -32_600}} = json_response(mcp(tech_lead, %{id: 1}), 200)
  end

  test "a call with no arguments runs the tool with none", %{tech_lead: tech_lead} do
    assert %{"isError" => false, "content" => [%{"text" => text}]} =
             request(tech_lead, "tools/call", %{name: "who_am_i"})["result"]

    assert Jason.decode!(text)["role"] == "tech_lead"
  end

  test "a GET of the route names the method POST", %{tech_lead: tech_lead} do
    assert json_response(get(tech_lead, "/api/mcp"), 405)["reason"] =~ "POST"
  end

  test "a caller with no token gets 401 before any tool" do
    caller = as(build_conn(), LinuxUserHeader.conductor(), nil)
    assert json_response(mcp(caller, %{jsonrpc: "2.0", id: 1, method: "tools/list"}), 401)
  end
end
