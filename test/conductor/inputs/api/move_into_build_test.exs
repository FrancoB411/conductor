defmodule Conductor.Inputs.API.MoveIntoBuildTest do
  # conductor#325: the replies of the Command move_into_build that the scenarios do not reach: the Owner's move with no
  # grant, a repeat that ObanUniqueJob drops, and a request with no Card. conductor#675: a move that the Board refuses
  # gives its grant back, but never past the grant's first time limit.
  # Not async: the StateKeeper is a named process.
  use ExUnit.Case, async: false
  import Phoenix.ConnTest
  import Plug.Conn
  import Conductor.Test.APIRequests, only: [as: 3, chat_line: 2]

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.BoardActions
  alias Conductor.Inputs.API.Grants
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Scope
  alias Conductor.Test.APIRequests
  alias Conductor.Test.LinuxUserHeader

  @endpoint ConductorWeb.Endpoint

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)

    # The API reads the time from the StateKeeper (conductor#126); the fingerprint of a move with no grant holds it.
    :ok = APIRequests.clock_fact()
    start_supervised!(Fake)
    {:ok, owner: as(build_conn(), LinuxUserHeader.owner(), nil)}
  end

  defp move(conn, params) do
    conn
    |> put_req_header("content-type", "application/json")
    |> post("/api/commands/move_into_build", Jason.encode!(params))
  end

  test "the Owner moves a Card with no grant, and a repeat in the same second is dropped", %{
    owner: owner
  } do
    card = "conductor##{System.unique_integer([:positive])}"
    Fake.add_card(card)

    assert json_response(move(owner, %{card: card}), 202) == %{
             "kept" => "move_into_build",
             "card" => card
           }

    assert json_response(move(owner, %{card: card}), 409)["reason"] =~ "kept already"

    Oban.drain_queue(queue: :default)
    assert Fake.moves(card) == ["Build"]

    log = json_response(get(owner, "/api/queries/action_log", %{card: card}), 200)

    assert [%{"reason" => "Moved into Build: the Owner asked through the API."}] =
             log["actions"]
  end

  test "a request with no Card gets 422", %{owner: owner} do
    assert json_response(move(owner, %{}), 422)["reason"] =~ "needs the parameter card"
  end

  describe "a move that the Board refuses (conductor#675)" do
    setup do
      Twin.new_org()
      BoardActions.use_git_host(Gitea)
      card = Twin.add_card()
      Twin.take_off_board(card)
      {:ok, card: card, tech_lead: APIRequests.tech_lead_chat()}
    end

    test "gives the grant back when the job stops, and the Action log says so", %{
      card: card,
      tech_lead: tech_lead
    } do
      %{"id" => id} = grant(tech_lead, card)
      assert json_response(move(tech_lead, %{card: card}), 202)
      assert move_grants(card) == []

      Oban.drain_queue(queue: :default)

      assert [%{id: ^id, count: 1}] = move_grants(card)
      assert {:ok, [%{result: result}]} = StateKeeper.actions_of(card)
      assert result =~ "not_in_project" and result =~ "the Owner's grant stays live"
    end

    test "keeps a grant ended whose time ran out before the job stopped", %{
      card: card,
      tech_lead: tech_lead
    } do
      %{"expires_at" => expires_at} = grant(tech_lead, card)
      assert json_response(move(tech_lead, %{card: card}), 202)

      :ok = APIRequests.clock_fact(DateTime.from_unix!(expires_at + 1))
      Oban.drain_queue(queue: :default)

      # The grant stays ended at its count: no read ends it a second time, at its time limit.
      {live, late} = StateKeeper.live_grants(Scope.tech_lead_account(), StateKeeper.now())
      assert Enum.filter(live ++ late, &(&1.card == card)) == []
    end

    test "the Owner's move spends no grant, and its reason names none", %{
      card: card,
      owner: owner
    } do
      assert json_response(move(owner, %{card: card}), 202)
      Oban.drain_queue(queue: :default)

      assert {:ok, [%{result: result}]} = StateKeeper.actions_of(card)
      assert result =~ "not_in_project"
      refute result =~ "grant"
    end
  end

  # The Owner's line "start <card>" in the TechLead's chat: the one grant it records.
  defp grant(tech_lead, card) do
    assert %{"granted" => [grant]} = json_response(chat_line(tech_lead, "start #{card}"), 201)
    grant
  end

  defp move_grants(card) do
    Enum.filter(
      Grants.live(Scope.tech_lead_account(), StateKeeper.now()),
      &(&1.rule == "move_into_build" and &1.card == card)
    )
  end
end
