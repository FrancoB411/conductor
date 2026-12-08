defmodule Conductor.Inputs.API.BlockerRouteTest do
  # conductor#338: the replies of the Commands link_blocker and unlink_blocker that the scenarios do not reach: a
  # request with no blocker, and a second request in the same second of the Clock.
  # Not async: the StateKeeper is a named process.
  use ExUnit.Case, async: false
  import Phoenix.ConnTest
  import Plug.Conn
  import Conductor.Test.APIRequests, only: [as: 3]

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.Test.APIRequests
  alias Conductor.Test.KeptJobs
  alias Conductor.Test.LinuxUserHeader
  alias Conductor.Tokens

  @endpoint ConductorWeb.Endpoint

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)

    # The API reads the time from the StateKeeper (conductor#126); the fingerprint holds that time.
    :ok = APIRequests.clock_fact()
    start_supervised!(Fake)
    tech_lead = as(build_conn(), LinuxUserHeader.conductor(), Tokens.tech_lead())
    {:ok, tech_lead: put_req_header(tech_lead, "content-type", "application/json")}
  end

  test "a request with no blocker gets 422, and keeps no Command", %{tech_lead: tech_lead} do
    for name <- ~w(link_blocker unlink_blocker) do
      reply = post(tech_lead, "/api/commands/#{name}", Jason.encode!(%{card: "conductor#81"}))

      assert json_response(reply, 422)["reason"] ==
               "the Command #{name} needs the parameters card and blocker, each as <repo>#<n>"
    end

    assert KeptJobs.commands("conductor#81") == []
  end

  test "a second request in the same second of the Clock gets 409, and the link runs once", %{
    tech_lead: tech_lead
  } do
    body = Jason.encode!(%{card: "conductor#81", blocker: "app-template#35"})
    first = post(tech_lead, "/api/commands/link_blocker", body)
    second = post(tech_lead, "/api/commands/link_blocker", body)

    assert json_response(first, 202)["kept"] == "link_blocker"

    assert json_response(second, 409)["reason"] ==
             "a link_blocker of conductor#81 on app-template#35 is kept already in this second"

    assert KeptJobs.commands("conductor#81") == ["link_blocker"]
    _counts = Oban.drain_queue(queue: :default)
    assert {:ok, [%{card: "app-template#35"}]} = Fake.blockers("conductor#81")
  end
end
