defmodule Conductor.Inputs.API.OneGrantPerCardTest do
  @moduledoc """
  One grant per Card, spent once (guides/architecture/tool-policy.md, section 4; conductor#447). The Owner can grant
  the move of one Card into Build with three lines: "yes" to the TechLead's reply that offers it (conductor#461), "build <n>", and "move <repo>#<n>
  into Build". However many of them name the Card, it holds one live grant, and that grant moves it once.

  Each request goes through the real Endpoint, as in the TechLead's chat. Not async: the StateKeeper is a named process.
  """

  use ExUnit.Case, async: false

  import Phoenix.ConnTest

  import Conductor.Test.APIRequests,
    only: [as: 3, call_tool: 3, chat_line: 2, move_grants: 0, tech_lead_reply: 2]

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.Core.Facts.Column
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Test.LinuxUserHeader
  alias Conductor.Tokens

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    tech_lead = Conductor.Test.APIRequests.tech_lead_chat()
    start_supervised!(Fake)
    {:ok, tech_lead: tech_lead}
  end

  test "each line that grants the move of a Card gives the same one grant, and it moves the Card once",
       %{
         tech_lead: tech_lead
       } do
    number = 800_000 + System.unique_integer([:positive])
    card = "conductor##{number}"
    Fake.add_card(card)
    :ok = StateKeeper.update(%Column{card: card, column: "Ready"})

    reply = tech_lead_reply(tech_lead, "Start card #{card}: A Card to start?")
    assert %{"checked" => true} = json_response(reply, 200)
    assert %{"granted" => [%{"id" => id}]} = json_response(chat_line(tech_lead, "yes"), 201)

    for line <- [
          "build #{number}",
          "start #{number}, #{card}",
          "move #{card} and #{card} into Build"
        ] do
      assert %{"granted" => [%{"id" => ^id}]} = json_response(chat_line(tech_lead, line), 201),
             line
    end

    assert [%{id: ^id, count: 1}] = move_grants(card)

    assert %{"isError" => false} = call_tool(tech_lead, "move_into_build", %{card: card})
    assert %{"isError" => true} = call_tool(tech_lead, "move_into_build", %{card: card})
    Oban.drain_queue(queue: :default)

    assert Fake.moves(card) == ["Build"]
    assert move_grants(card) == []
  end

  defp move_grants(card), do: Enum.filter(move_grants(), &(&1.card == card))
end
