defmodule Conductor.Features.Conductor447Test do
  # dendral/conductor#447: the Owner grants the move that the TechLead offered with "yes", "go" or "do it", or names a
  # Card by its number with "build <n>" or "start <n>". The TechLead's offer goes through the real Endpoint's MCP route,
  # and the Owner's line through the TechLead's UserPromptSubmit hook, as in the chat (guides/architecture/boundary.md,
  # rules 1 and 2). The GitHost is the Fake.
  #
  # Each number of a scenario maps to a new number, so no Card or grant of another test meets it.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper is a named process.
  use Cabbage.Feature, async: false, file: "conductor-447.feature"

  import Phoenix.ConnTest
  import Conductor.Test.APIRequests, only: [as: 3, call_tool: 3, chat_line: 2, move_grants: 0]

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.Core.Facts.Column
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Test.LinuxUserHeader
  alias Conductor.Tokens

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    tech_lead = Conductor.Test.APIRequests.tech_lead_chat()
    start_supervised!(Fake)
    {:ok, %{tech_lead: tech_lead}}
  end

  # Scenario: Yes to an offer

  defgiven ~r/^the TechLead offered the move of conductor#(?<n>\d+) with the Command offer_move\z/,
           %{n: n},
           %{tech_lead: tech_lead} do
    number = test_number()
    card = "conductor##{number}"
    Fake.add_card(card)
    reply = call_tool(tech_lead, "offer_move", %{cards: card})
    assert %{"isError" => false, "content" => [%{"text" => text}]} = reply
    assert %{"offered" => [^card]} = Jason.decode!(text)
    {:ok, %{numbers: %{n => number}}}
  end

  defwhen ~r/^the Owner types "(?<line>[^"]+)"\z/,
          %{line: line},
          %{tech_lead: tech_lead} = step_state do
    numbers = Map.get(step_state, :numbers, %{})

    line =
      Enum.reduce(numbers, line, fn {n, number}, line -> String.replace(line, n, "#{number}") end)

    before = move_grants()
    reply = chat_line(tech_lead, line)
    {:ok, %{reply: reply, before: before}}
  end

  defthen ~r/^the TechLead may move conductor#(?<n>\d+) into Build once\z/,
          %{n: n},
          %{numbers: numbers, reply: reply, tech_lead: tech_lead} do
    card = "conductor##{numbers[n]}"
    assert %{"granted" => granted} = json_response(reply, 201)
    assert [%{"rule" => "move_into_build", "card" => ^card, "count" => 1}] = List.wrap(granted)

    assert %{"isError" => false} = call_tool(tech_lead, "move_into_build", %{card: card})
    Oban.drain_queue(queue: :default)
    assert Fake.moves(card) == ["Build"]

    # The grant is spent: a second call finds none, and the Card moves once.
    assert %{"isError" => true} = call_tool(tech_lead, "move_into_build", %{card: card})
    Oban.drain_queue(queue: :default)
    assert Fake.moves(card) == ["Build"]
    refute Enum.any?(move_grants(), &(&1.card == card))
  end

  # Scenario: Yes with no offer

  defgiven ~r/^no offer is open\z/, _, %{tech_lead: tech_lead} do
    # Each line of the Owner ends the open offer, so this line leaves none.
    assert %{"granted" => nil} = json_response(chat_line(tech_lead, "good morning"), 200)
    :ok
  end

  defthen ~r/^Conductor grants nothing\z/, _, %{reply: reply, before: before} do
    assert %{"granted" => nil, "reason" => reason} = json_response(reply, 200)
    assert reason =~ "no move is offered"
    assert move_grants() == before
  end

  # Scenario: A short form

  defgiven ~r/^the Card conductor#(?<n>\d+) exists\z/, %{n: n}, _ do
    number = test_number()
    card = "conductor##{number}"
    Fake.add_card(card)
    :ok = StateKeeper.update(%Column{card: card, column: "Ready"})
    {:ok, %{numbers: %{n => number}}}
  end

  # Scenario: A short form that names two repos

  defgiven ~r/^conductor#(?<n>\d+) and Dendral-Platform#\d+ both exist\z/, %{n: n}, _ do
    number = test_number()

    for card <- ["conductor##{number}", "Dendral-Platform##{number}"],
        do: :ok = StateKeeper.update(%Column{card: card, column: "Ready"})

    {:ok, %{numbers: %{n => number}}}
  end

  defthen ~r/^Conductor grants nothing and says which repo to name\z/,
          _,
          %{numbers: numbers, reply: reply, before: before} do
    [number] = Map.values(numbers)
    assert %{"granted" => nil, "reason" => reason} = json_response(reply, 200)
    assert reason =~ "conductor##{number}"
    assert reason =~ "Dendral-Platform##{number}"
    assert reason =~ "build <repo>##{number}"
    assert move_grants() == before
  end

  # A number that no other test's Card holds.
  defp test_number, do: 900_000 + System.unique_integer([:positive])
end
