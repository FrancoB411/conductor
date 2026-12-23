defmodule Conductor.Inputs.API.PutInDraftTest do
  # conductor#714: what the time in the fingerprint of put_in_draft leaves as it was: a Card in another column stays
  # there, and a second start_engineer is dropped. Also the replies that the scenarios do not reach.
  # Not async: the StateKeeper and the test GitHost are named processes.
  use ExUnit.Case, async: false
  import Phoenix.ConnTest
  import Plug.Conn
  import Conductor.Test.APIRequests, only: [as: 3, clock_fact: 1]

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.Test.LinuxUserHeader
  alias Conductor.Tokens

  @endpoint ConductorWeb.Endpoint
  @card "conductor#81"

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    :ok = clock_fact(~U[2026-12-23 13:00:00Z])
    start_supervised!(Fake)

    {:ok,
     owner: as(build_conn(), LinuxUserHeader.owner(), nil),
     tech_lead: as(build_conn(), LinuxUserHeader.conductor(), Tokens.tech_lead())}
  end

  defp send_command(conn, name, params) do
    conn
    |> put_req_header("content-type", "application/json")
    |> post("/api/commands/#{name}", Jason.encode!(params))
  end

  test "a request with no Card gets 422, and keeps no Command", %{tech_lead: tech_lead} do
    assert json_response(send_command(tech_lead, "put_in_draft", %{}), 422)["reason"] ==
             "the Command put_in_draft needs the parameter card, as <repo>#<n>"

    assert %{success: 0} = Oban.drain_queue(queue: :default)
  end

  test "a Card in Build stays in Build, and the job stops", %{tech_lead: tech_lead} do
    Fake.add_card(@card)
    Fake.move(@card, "Build")
    assert json_response(send_command(tech_lead, "put_in_draft", %{card: @card}), 202)
    assert %{cancelled: 1, success: 0} = Oban.drain_queue(queue: :default)
    assert Fake.column(@card) == {:ok, "Build"}
  end

  test "a second start_engineer at a later second is dropped", %{owner: owner} do
    assert json_response(send_command(owner, "start_engineer", %{card: @card}), 202)
    :ok = clock_fact(~U[2026-12-23 14:00:00Z])

    assert json_response(send_command(owner, "start_engineer", %{card: @card}), 409)["reason"] ==
             "a start_engineer of #{@card} is kept already, so ObanUniqueJob dropped this one"
  end
end
