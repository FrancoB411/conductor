defmodule Conductor.Features.Conductor325Test do
  # dendral/conductor#325: the Owner writes "move <repo>#<n> into Build" in the TechLead's chat, and the TechLead moves
  # that Card into Build with the tool move_into_build. The Owner's line comes through the TechLead's UserPromptSubmit
  # hook, as it does in the chat, and each tool call goes through the real Endpoint's MCP route, so the Authenticator
  # and the Authorizer see each request (guides/architecture/boundary.md, rules 1 and 2). The GitHost is the Fake.
  #
  # Each Card of a scenario maps to a new test Card, so no grant of another test meets it.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper is a named process.
  use Cabbage.Feature, async: false, file: "conductor-325.feature"

  import Phoenix.ConnTest
  import Plug.Conn
  import Conductor.Test.APIRequests, only: [as: 3, card_in: 1]

  alias Conductor.Adapters.GitHost.Fake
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
    start_supervised!(Fake)
    {:ok, %{tech_lead: as(build_conn(), LinuxUserHeader.conductor(), Tokens.tech_lead())}}
  end

  # Scenario: The TechLead moves a granted Card into Build

  defgiven ~r/^the Owner wrote "move (?<card>[\w-]+#\d+) into Build"(?: in the TechLead chat)?\z/,
           %{card: name},
           %{tech_lead: tech_lead} do
    cards = test_cards([name])
    line = "move #{cards[name]} into Build"
    assert %{"granted" => [grant]} = json_response(prompt(tech_lead, line), 201)
    assert %{"rule" => "move_into_build", "card" => card, "count" => 1} = grant
    assert card == cards[name]
    {:ok, %{cards: cards, owner_line: line}}
  end

  defgiven ~r/^(?<card>[\w-]+#\d+) is in Draft\z/, %{card: name}, %{cards: cards} do
    Fake.add_card(cards[name])
    assert Fake.column(cards[name]) == {:ok, "Draft"}
    :ok
  end

  defwhen ~r/^the TechLead calls move_into_build for (?<card>[\w-]+#\d+)\z/,
          %{card: name},
          %{tech_lead: tech_lead} = step_state do
    cards = Map.get_lazy(step_state, :cards, fn -> test_cards([name]) end)
    reply = call_tool(tech_lead, "move_into_build", %{card: cards[name]})
    Oban.drain_queue(queue: :default)
    {:ok, %{cards: cards, reply: reply}}
  end

  defthen ~r/^the GitHost moves (?<card>[\w-]+#\d+) into Build\z/,
          %{card: name},
          %{cards: cards, reply: reply} do
    card = cards[name]
    assert %{"isError" => false, "content" => [%{"text" => text}]} = reply
    assert Jason.decode!(text) == %{"kept" => "move_into_build", "card" => card}
    assert Fake.moves(card) == ["Build"]
    assert Fake.column(card) == {:ok, "Build"}
  end

  defthen ~r/^the Action log of (?<card>[\w-]+#\d+) names the Owner's line as the Reason\z/,
          %{card: name},
          %{cards: cards, owner_line: line, tech_lead: tech_lead} do
    card = cards[name]
    log = json_response(get(tech_lead, "/api/queries/action_log", %{card: card}), 200)
    assert [%{"command" => "move_into_build", "reason" => reason}] = log["actions"]
    assert reason =~ ~s("#{line}")
  end

  defthen ~r/^the grant is spent\z/, _, %{cards: cards, tech_lead: tech_lead} do
    assert move_grants() == []
    [card] = Map.values(cards)

    # A second call finds no grant: the Card moves once.
    reply = call_tool(tech_lead, "move_into_build", %{card: card})
    assert %{"isError" => true} = reply
    Oban.drain_queue(queue: :default)
    assert Fake.moves(card) == ["Build"]
  end

  # Scenario: Conductor refuses a move with no grant

  defgiven ~r/^no live grant names (?<card>[\w-]+#\d+)\z/, %{card: name}, _ do
    cards = test_cards([name])
    Fake.add_card(cards[name])
    Fake.move(cards[name], "Ready")
    assert move_grants() == []
    {:ok, %{cards: cards}}
  end

  defthen ~r/^Conductor refuses the call and names the line the Owner writes to grant it\z/,
          _,
          %{cards: cards, reply: reply} do
    [card] = Map.values(cards)
    assert %{"isError" => true, "content" => [%{"text" => text}]} = reply
    assert %{"error" => "forbidden", "reason" => reason} = Jason.decode!(text)
    assert reason =~ ~s("move #{card} into Build")
  end

  defthen ~r/^(?<card>[\w-]+#\d+) stays in its column\z/, %{card: name}, %{cards: cards} do
    assert Fake.column(cards[name]) == {:ok, "Ready"}
    assert Fake.moves(cards[name]) == ["Ready"]
  end

  # Scenario: One line grants several Cards

  defgiven ~r/^the Owner wrote "move (?<a>[\w-]+#\d+), (?<b>[\w-]+#\d+) and (?<c>[\w-]+#\d+) into Build"\z/,
           %{a: a, b: b, c: c},
           %{tech_lead: tech_lead} do
    cards = test_cards([a, b, c])
    for {_name, card} <- cards, do: Fake.add_card(card)
    line = "move #{cards[a]}, #{cards[b]} and #{cards[c]} into Build"
    assert %{"granted" => granted} = json_response(prompt(tech_lead, line), 201)
    assert Enum.sort(for g <- granted, do: g["card"]) == Enum.sort(Map.values(cards))
    {:ok, %{cards: cards}}
  end

  defwhen ~r/^the TechLead calls move_into_build for each of them\z/,
          _,
          %{cards: cards, tech_lead: tech_lead} do
    replies =
      for {_name, card} <- cards, do: call_tool(tech_lead, "move_into_build", %{card: card})

    Oban.drain_queue(queue: :default)
    {:ok, %{replies: replies}}
  end

  defthen ~r/^each Card moves into Build once\z/, _, %{cards: cards, replies: replies} do
    for reply <- replies, do: assert(%{"isError" => false} = reply)
    for {_name, card} <- cards, do: assert(Fake.moves(card) == ["Build"])
    assert move_grants() == []
  end

  # Scenario: An Engineer cannot spend the grant

  defwhen ~r/^the Engineer of a Card calls move_into_build for (?<card>[\w-]+#\d+)\z/,
          %{card: name},
          %{cards: cards} do
    card = cards[name]
    Fake.add_card(card)
    own = card_in("Build")
    engineer = as(build_conn(), LinuxUserHeader.card_user(own), TokenFiles.engineer(own))

    # The Engineer sees no such tool, and the route of the Command refuses it.
    tool = mcp(engineer, "tools/call", %{name: "move_into_build", arguments: %{card: card}})

    command =
      engineer
      |> put_req_header("content-type", "application/json")
      |> post("/api/commands/move_into_build", Jason.encode!(%{card: card}))

    Oban.drain_queue(queue: :default)
    {:ok, %{tool: tool, command: command}}
  end

  defthen ~r/^Conductor refuses the call\z/, _, %{cards: cards, tool: tool, command: command} do
    [card] = Map.values(cards)

    assert %{"error" => %{"message" => "no tool named move_into_build for the Role engineer"}} =
             json_response(tool, 200)

    assert json_response(command, 403)["reason"] =~ "may not move_into_build"
    assert Fake.moves(card) == []
    assert [%{card: ^card}] = move_grants()
  end

  # A new test Card for each name of a scenario.
  defp test_cards(names),
    do: Map.new(names, &{&1, "conductor##{System.unique_integer([:positive])}"})

  # The live grants of the TechLead that move a Card into Build.
  defp move_grants do
    {live, _late} = StateKeeper.live_grants(Scope.tech_lead_account(), StateKeeper.now())
    Enum.filter(live, &(&1.rule == "move_into_build"))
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

  defp mcp(conn, method, params) do
    conn
    |> put_req_header("content-type", "application/json")
    |> post("/api/mcp", Jason.encode!(%{jsonrpc: "2.0", id: 1, method: method, params: params}))
  end

  defp call_tool(conn, name, arguments),
    do: json_response(mcp(conn, "tools/call", %{name: name, arguments: arguments}), 200)["result"]
end
