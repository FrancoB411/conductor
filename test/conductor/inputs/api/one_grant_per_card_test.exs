defmodule Conductor.Inputs.API.OneGrantPerCardTest do
  @moduledoc """
  One grant per Card, spent once (guides/architecture/tool-policy.md, section 4; conductor#447). The Owner can grant
  the move of one Card into Build with three lines: "yes" to the TechLead's reply that offers it (conductor#461), "build <n>", and "move <repo>#<n>
  into Build". However many of them name the Card, it holds one live grant, and that grant moves it once. The line
  "merge <repo>#<n>" (conductor#652) keeps the same rule: a Card holds one live grant of its merge. A move that the Board
  refuses spends no grant (conductor#675): the grant is live again, with its first time limit, and it moves the Card once
  after the TechLead puts the Card in Draft.

  Each request goes through the real Endpoint, as in the TechLead's chat. Not async: the StateKeeper is a named process.
  """

  use ExUnit.Case, async: false

  import Phoenix.ConnTest

  import Conductor.Test.APIRequests,
    only: [as: 3, call_tool: 3, chat_line: 2, move_grants: 0, tech_lead_reply: 2]

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.BoardActions
  alias Conductor.Core.Facts.Column
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Scope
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

  test "a second merge line for a Card with a live merge grant gives the same one grant, spent once (conductor#652)",
       %{tech_lead: tech_lead} do
    card = "conductor##{800_000 + System.unique_integer([:positive])}"
    Fake.add_card(card)

    assert %{"granted" => %{"id" => id, "rule" => "approve_merge"}} =
             json_response(chat_line(tech_lead, "merge #{card}"), 201)

    assert %{"granted" => %{"id" => ^id}} =
             json_response(chat_line(tech_lead, "Merge #{card}, thanks"), 201)

    assert [%{id: ^id, count: 1}] = merge_grants(card)

    assert %{"isError" => false} = call_tool(tech_lead, "approve_merge", %{card: card})
    assert %{"isError" => true} = call_tool(tech_lead, "approve_merge", %{card: card})
    assert merge_grants(card) == []
  end

  test "a move that the Board refuses gives the grant back, and the one grant moves the Card once after (conductor#675)",
       %{tech_lead: tech_lead} do
    BoardActions.use_git_host(Gitea)
    Twin.new_org()
    card = Twin.add_card()

    assert %{"granted" => [%{"id" => id, "expires_at" => expires_at}]} =
             json_response(chat_line(tech_lead, "start #{card}"), 201)

    Twin.take_off_board(card)
    assert %{"isError" => false} = call_tool(tech_lead, "move_into_build", %{card: card})
    Oban.drain_queue(queue: :default)

    assert Twin.column(card) == nil
    assert [%{id: ^id, count: 1, expires_at: ^expires_at}] = move_grants(card)

    # A second line finds the grant that the refused move gave back, and records no other.
    assert %{"granted" => [%{"id" => ^id}]} =
             json_response(chat_line(tech_lead, "start #{card}"), 201)

    Twin.move(card, "Draft")
    assert %{"isError" => false} = call_tool(tech_lead, "move_into_build", %{card: card})
    Oban.drain_queue(queue: :default)

    assert Twin.column(card) == "Build"
    assert move_grants(card) == []
    assert %{"isError" => true} = call_tool(tech_lead, "move_into_build", %{card: card})
  end

  defp merge_grants(card) do
    {live, _late} =
      StateKeeper.live_grants(Scope.tech_lead_account(), StateKeeper.now())

    Enum.filter(live, &(&1.rule == "approve_merge" and &1.card == card))
  end

  defp move_grants(card), do: Enum.filter(move_grants(), &(&1.card == card))
end
