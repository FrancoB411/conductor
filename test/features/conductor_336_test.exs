defmodule Conductor.Features.Conductor336Test do
  # dendral/conductor#336: the Owner writes "set <setting> to <value>" in the TechLead's chat, and the TechLead saves
  # that Setting with the tool set_setting. The Owner's line comes through the TechLead's UserPromptSubmit hook, as it
  # does in the chat, and each tool call goes through the real Endpoint's MCP route, so the Authenticator and the
  # Authorizer see each request (guides/architecture/boundary.md, rules 1 and 2). The Poller pass runs on the test
  # GitHost and the test Engineer, as in the test of conductor#203.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper is a named process.
  use Cabbage.Feature, async: false, file: "conductor-336.feature"

  import Phoenix.ConnTest
  import Plug.Conn
  import Conductor.Test.APIRequests, only: [as: 3, card_in: 1]
  import Conductor.Test.MCPCalls, only: [mcp: 3, call_tool: 3]

  alias Conductor.BoardActions
  alias Conductor.Core.Events.BuildQueue
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Scope
  alias Conductor.Test.LinuxUserHeader
  alias Conductor.Test.TokenFiles
  alias Conductor.Tokens

  @endpoint ConductorWeb.Endpoint

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    # The API reads the time from the StateKeeper (conductor#126).
    :ok = Conductor.Test.APIRequests.clock_fact()
    {:ok, _board} = BoardActions.start_board()
    {:ok, %{tech_lead: as(build_conn(), LinuxUserHeader.conductor(), Tokens.tech_lead())}}
  end

  # Scenario: The TechLead saves a granted Setting

  defgiven ~r/^the Owner wrote "set (?<setting>\w+) to (?<value>\d+)"(?: in the TechLead chat| and the maximum is (?<max>\d+))?\z/,
           %{setting: setting, value: value} = words,
           %{tech_lead: tech_lead} do
    line = "set #{setting} to #{value}"
    assert %{"granted" => grant} = json_response(prompt(tech_lead, line), 201)

    assert %{"rule" => "set_setting", "setting" => ^setting, "card" => nil, "count" => 1} =
             grant

    assert grant["value"] == String.to_integer(value)

    if max = present(words[:max]),
      do: assert({:ok, %{settings: %{"max_engineers" => ^max}}} = StateKeeper.controls())

    {:ok, %{owner_line: line}}
  end

  defwhen ~r/^the TechLead calls set_setting with (?<setting>\w+) (?<value>\d+)\z/,
          %{setting: setting, value: value},
          %{tech_lead: tech_lead} do
    {:ok, %{reply: call_tool(tech_lead, "set_setting", %{setting: setting, value: value})}}
  end

  defthen ~r/^Conductor saves (?<setting>\w+) as (?<value>\d+)\z/,
          %{setting: setting, value: value},
          %{reply: reply} do
    value = String.to_integer(value)
    assert %{"isError" => false, "content" => [%{"text" => text}]} = reply
    assert %{"saved" => %{^setting => ^value}} = Jason.decode!(text)
    assert {:ok, %{settings: %{^setting => ^value}}} = StateKeeper.controls()
    :ok
  end

  defthen ~r/^the next Poller pass reads (?<value>\d+)\z/, %{value: value}, _context do
    value = String.to_integer(value)
    Phoenix.PubSub.subscribe(Conductor.PubSub, "events")
    StopsPass.run(DateTime.add(DateTime.utc_now(), 10))
    Oban.drain_queue(queue: :default)
    assert_receive {:event, %BuildQueue{limit: ^value}}
    :ok
  end

  defthen ~r/^the grant is spent\z/, _, %{tech_lead: tech_lead} do
    assert setting_grants() == []

    # A second call finds no grant.
    reply = call_tool(tech_lead, "set_setting", %{setting: "max_running_cards", value: "5"})
    assert %{"isError" => true} = reply
    :ok
  end

  # Scenario: Conductor refuses a value that the grant does not name

  defthen ~r/^Conductor refuses the call and names the line the Owner writes to grant it\z/,
          _,
          %{reply: reply} do
    assert %{"error" => "forbidden", "reason" => reason} = refusal(reply)
    assert reason =~ ~s("set max_running_cards to 6")
    # The grant for 5 stays: a refused call spends nothing.
    assert [%{setting: "max_running_cards", value: 5}] = setting_grants()
    :ok
  end

  defthen ~r/^(?<setting>\w+) keeps its value\z/, %{setting: setting}, _context do
    assert {:ok, %{saved?: false, settings: %{^setting => 6}}} = StateKeeper.controls()
    :ok
  end

  # Scenario: Conductor refuses a value out of range

  defthen ~r/^Conductor refuses the call with the range of the Setting\z/, _, %{reply: reply} do
    assert %{"reason" => reason} = refusal(reply)
    assert reason =~ "max_running_cards: The limit is a whole number from 1 to the maximum, 6."
    assert {:ok, %{saved?: false}} = StateKeeper.controls()
    :ok
  end

  # Scenario: An Engineer cannot spend the grant

  defwhen ~r/^the Engineer of a Card calls set_setting with (?<setting>\w+) (?<value>\d+)\z/,
          %{setting: setting, value: value},
          _context do
    own = card_in("Build")
    engineer = as(build_conn(), LinuxUserHeader.card_user(own), TokenFiles.engineer(own))

    # The Engineer sees no such tool, and the route of the Command refuses it.
    tool =
      mcp(engineer, "tools/call", %{
        name: "set_setting",
        arguments: %{setting: setting, value: value}
      })

    command =
      engineer
      |> put_req_header("content-type", "application/json")
      |> post("/api/commands/set_setting", Jason.encode!(%{setting: setting, value: value}))

    {:ok, %{tool: tool, command: command}}
  end

  defthen ~r/^Conductor refuses the call\z/, _, %{tool: tool, command: command} do
    assert %{"error" => %{"message" => "no tool named set_setting for the Role engineer"}} =
             json_response(tool, 200)

    assert json_response(command, 403)["reason"] =~ "may not set_setting"
    assert {:ok, %{saved?: false}} = StateKeeper.controls()
    assert [%{setting: "max_running_cards", value: 5}] = setting_grants()
    :ok
  end

  # The live grants of the TechLead that save a Setting.
  defp setting_grants do
    {live, _late} = StateKeeper.live_grants(Scope.tech_lead_account(), StateKeeper.now())
    Enum.filter(live, &(&1.rule == "set_setting"))
  end

  defp present(nil), do: nil
  defp present(""), do: nil
  defp present(number), do: String.to_integer(number)

  defp refusal(reply) do
    assert %{"isError" => true, "content" => [%{"text" => text}]} = reply
    Jason.decode!(text)
  end

  # The UserPromptSubmit hook's request of the TechLead's chat line `line`.
  defp prompt(conn, line) do
    conn
    |> put_req_header("content-type", "application/json")
    |> post(
      "/api/hooks/user_prompt_submit",
      Jason.encode!(%{"hook_event_name" => "UserPromptSubmit", "prompt" => line})
    )
  end
end
