defmodule Conductor.Features.Conductor714Test do
  # dendral/conductor#714: Conductor runs each put_in_draft that the TechLead sends, except a second one in the same
  # second. Before it, the kept job of the first request dropped each later one: Dendral-Platform#829 stayed off the
  # Board.
  #
  # The steps drive the real Gitea Adapter through the Gitea twin (test/support/adapters/git_host/gitea/twin.ex), and
  # the TechLead calls the MCP tool. The Card of each scenario is a Card of the twin, in place of conductor#81.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the steps name the Gitea module as the GitHost Adapter in the app's config, and the StateKeeper is a
  # named process.
  use Cabbage.Feature, async: false, file: "conductor-714.feature"

  import Phoenix.ConnTest
  import Plug.Conn, only: [put_req_header: 3]
  import Conductor.Test.APIRequests, only: [as: 3, call_tool: 3, clock_fact: 1]

  alias Conductor.Adapters.GitHost
  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.BoardActions
  alias Conductor.Test.LinuxUserHeader
  alias Conductor.Tokens

  @endpoint ConductorWeb.Endpoint

  @first ~U[2026-12-23 13:00:00Z]
  @hour_later ~U[2026-12-23 14:00:00Z]

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    Twin.new_org()
    BoardActions.use_git_host(Gitea)
    :ok = clock_fact(@first)
    {:ok, %{tech_lead: as(build_conn(), LinuxUserHeader.conductor(), Tokens.tech_lead())}}
  end

  # Both scenarios

  defgiven ~r/^Conductor put conductor#81 in Draft an hour ago\z/, _, %{tech_lead: tech_lead} do
    card = card_off_board()
    assert %{"isError" => false} = put_in_draft(tech_lead, card)
    assert %{success: 1} = Oban.drain_queue(queue: :default)
    assert Twin.column(card) == "Draft"
    :ok = clock_fact(@hour_later)
    {:ok, %{card: card}}
  end

  defwhen ~r/^the TechLead calls put_in_draft for conductor#81\z/,
          _,
          %{card: card, tech_lead: tech_lead} do
    reply = put_in_draft(tech_lead, card)
    {:ok, %{reply: reply, ran: Oban.drain_queue(queue: :default)}}
  end

  # Scenario: The Card left the Board after the first request

  defgiven ~r/^conductor#81 is now on no column of the Board\z/, _, %{card: card} do
    Twin.take_off_board(card)
    assert Twin.column(card) == nil
    :ok
  end

  defthen ~r/^conductor#81 is in Draft on the Board\z/, _, %{card: card} do
    assert Twin.column(card) == "Draft"
    :ok
  end

  # Scenario: The Card is in Draft already

  defgiven ~r/^conductor#81 is still in Draft\z/, _, %{card: card} do
    assert Twin.column(card) == "Draft"
    :ok
  end

  defthen ~r/^the call succeeds\z/, _, %{reply: reply, ran: ran} do
    assert %{"isError" => false} = reply
    assert %{success: 1, failure: 0, cancelled: 0} = ran
    :ok
  end

  defthen ~r/^the Board holds conductor#81 once, in Draft\z/, _, %{card: card} do
    assert Twin.column(card) == "Draft"
    assert {:ok, cards} = GitHost.cards_in("Draft")
    assert Enum.count(cards, &(&1 == card)) == 1
    :ok
  end

  # The rule of the Card has one exception, which no scenario shows.
  test "a second put_in_draft in the same second gets 409, and the first runs once", %{
    tech_lead: tech_lead
  } do
    card = card_off_board()
    assert json_response(post_put_in_draft(tech_lead, card), 202)["kept"] == "put_in_draft"

    assert json_response(post_put_in_draft(tech_lead, card), 409)["reason"] ==
             "a put_in_draft of #{card} is kept already in this second"

    assert %{success: 1} = Oban.drain_queue(queue: :default)
    assert Twin.column(card) == "Draft"
  end

  defp card_off_board do
    card = Twin.add_card()
    Twin.take_off_board(card)
    card
  end

  defp put_in_draft(tech_lead, card), do: call_tool(tech_lead, "put_in_draft", %{card: card})

  # The REST route, which gives the status 409 that the MCP result leaves out.
  defp post_put_in_draft(tech_lead, card) do
    tech_lead
    |> put_req_header("content-type", "application/json")
    |> post("/api/commands/put_in_draft", Jason.encode!(%{card: card}))
  end
end
