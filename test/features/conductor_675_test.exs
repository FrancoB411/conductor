defmodule Conductor.Features.Conductor675Test do
  # dendral/conductor#675: a move into Build that the Board refuses keeps the Owner's grant live. The TechLead puts the
  # Card in Draft and moves it again with the same grant, with no new line of the Owner.
  #
  # Each scenario drives the real Gitea Adapter through the Gitea twin (test/support/adapters/git_host/gitea/twin.ex),
  # which refuses a move of a Card on no column of the Board, as Gitea does. The Owner's line goes through the
  # TechLead's UserPromptSubmit hook, and the TechLead spends the grant with its MCP tool, as conductor_652_test.exs
  # does. The Card of the line is the Card of the scenario, in place of conductor#661.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the steps name the Gitea module as the GitHost Adapter in the app's config, and the StateKeeper is a
  # named process.
  use Cabbage.Feature, async: false, file: "conductor-675.feature"

  import Phoenix.ConnTest
  import Conductor.Test.APIRequests, only: [call_tool: 3, chat_line: 2, move_grants: 0]

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.BoardActions
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Test.APIRequests

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    Twin.new_org()
    BoardActions.use_git_host(Gitea)
    {:ok, %{tech_lead: APIRequests.tech_lead_chat()}}
  end

  # Scenario: The Card is on no column of the Board

  defgiven ~r/^the Owner granted "start conductor#661"\z/, _, %{tech_lead: tech_lead} do
    card = Twin.add_card()
    {:ok, %{card: card, grant: grant(tech_lead, card)}}
  end

  defgiven ~r/^conductor#661 is on no column of the Board\z/, _, %{card: card} do
    Twin.take_off_board(card)
    :ok
  end

  defwhen ~r/^the TechLead sends move_into_build for conductor#661\z/,
          _,
          %{card: card, tech_lead: tech_lead} do
    move(tech_lead, card)
    :ok
  end

  defthen ~r/^the Board refuses the move\z/, _, %{card: card} do
    assert Twin.column(card) == nil
    assert {:ok, [action]} = StateKeeper.actions_of(card)
    assert action.result =~ "not_in_project"
    assert action.result =~ "the Owner's grant stays live"
    :ok
  end

  defthen ~r/^the grant of conductor#661 stays live\z/, _, %{card: card, grant: id} do
    assert [%{id: ^id, count: 1}] = card_grants(card)
    :ok
  end

  # Scenario: The TechLead tries again

  defgiven ~r/^a live grant whose move the Board refused\z/, _, %{tech_lead: tech_lead} do
    card = Twin.add_card()
    id = grant(tech_lead, card)
    Twin.take_off_board(card)
    move(tech_lead, card)
    assert [%{id: ^id}] = card_grants(card)
    {:ok, %{card: card, grant: id}}
  end

  defwhen ~r/^the TechLead puts the Card in Draft and sends move_into_build again\z/,
          _,
          %{card: card, tech_lead: tech_lead} do
    assert %{"isError" => false} = call_tool(tech_lead, "put_in_draft", %{card: card})
    Oban.drain_queue(queue: :default)
    assert Twin.column(card) == "Draft"
    move(tech_lead, card)
    :ok
  end

  defthen ~r/^the Card moves into Build\z/, _, %{card: card} do
    assert Twin.column(card) == "Build"
    :ok
  end

  defthen ~r/^the grant is spent\z/, _, %{card: card} do
    assert card_grants(card) == []
    :ok
  end

  # Scenario: A move that the Board does

  defgiven ~r/^the Owner granted "start conductor#661" and the Card is in Draft\z/,
           _,
           %{tech_lead: tech_lead} do
    card = Twin.add_card()
    assert Twin.column(card) == "Draft"
    {:ok, %{card: card, grant: grant(tech_lead, card)}}
  end

  defwhen ~r/^the TechLead sends move_into_build\z/, _, %{card: card, tech_lead: tech_lead} do
    move(tech_lead, card)
    :ok
  end

  defthen ~r/^the Card moves into Build and the grant is spent once\z/, _, %{card: card} do
    assert Twin.column(card) == "Build"
    assert card_grants(card) == []

    # A second move finds no grant: the one grant moved the Card once.
    assert %{"isError" => true} =
             call_tool(APIRequests.tech_lead_chat(), "move_into_build", %{card: card})

    :ok
  end

  # The Owner's line "start <card>" in the TechLead's chat: the id of the one grant it records.
  defp grant(tech_lead, card) do
    assert %{"granted" => [%{"id" => id}]} =
             json_response(chat_line(tech_lead, "start #{card}"), 201)

    id
  end

  # The TechLead spends the grant with its MCP tool, and ObanUniqueJob runs the move.
  defp move(tech_lead, card) do
    assert %{"isError" => false} = call_tool(tech_lead, "move_into_build", %{card: card})
    Oban.drain_queue(queue: :default)
  end

  defp card_grants(card), do: Enum.filter(move_grants(), &(&1.card == card))
end
