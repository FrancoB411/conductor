defmodule Conductor.Inputs.API.MoveIntoBuildTest do
  # conductor#325: the replies of the Command move_into_build that the scenarios do not reach: the Owner's move with no
  # grant, a repeat that ObanUniqueJob drops, and a request with no Card.
  # Not async: the StateKeeper is a named process.
  use ExUnit.Case, async: false
  import Phoenix.ConnTest
  import Plug.Conn
  import Conductor.Test.APIRequests, only: [as: 3]

  alias Conductor.Adapters.GitHost.Fake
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
end
