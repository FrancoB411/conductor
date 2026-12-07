defmodule Conductor.Inputs.API.RestartTechLeadTest do
  # conductor#291: the replies of the Command restart_tech_lead that the scenarios do not reach, and the restart of a
  # TechLead that runs on no tool or that moves to a named tool.
  # Not async: the StateKeeper and the test Engineer are named processes, and the test sets the app's config.
  use ExUnit.Case, async: false
  import Phoenix.ConnTest
  import Plug.Conn
  import Conductor.Test.APIRequests, only: [as: 3]

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.FakeAISession
  alias Conductor.Test.APIRequests
  alias Conductor.Test.LinuxUserHeader
  alias Conductor.Test.TokenFiles
  alias Conductor.Tokens

  @endpoint ConductorWeb.Endpoint

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)

    # The API reads the time from the StateKeeper (conductor#126); the fingerprint holds that time.
    :ok = APIRequests.clock_fact()
    start_supervised!(Fake)
    start_supervised!(FakeAISession)
    folder = Application.get_env(:conductor, :tech_lead_handoffs)
    on_exit(fn -> Application.put_env(:conductor, :tech_lead_handoffs, folder) end)
    {:ok, tech_lead: as(build_conn(), LinuxUserHeader.conductor(), Tokens.tech_lead())}
  end

  defp restart(conn, params) do
    reply =
      conn
      |> put_req_header("content-type", "application/json")
      |> post("/api/commands/restart_tech_lead", Jason.encode!(params))

    Oban.drain_queue(queue: :default)
    reply
  end

  defp tech_lead_starts,
    do: for({:tech_lead, prompt} <- FakeAISession.first_prompts(), do: prompt)

  test "a TechLead that runs on no tool starts on the tool of the config, with the hand-off it names",
       %{
         tech_lead: tech_lead
       } do
    assert json_response(restart(tech_lead, %{handoff: "/h/2026-12-06.md"}), 202) == %{
             "kept" => "restart_tech_lead",
             "handoff" => "/h/2026-12-06.md"
           }

    assert [prompt] = tech_lead_starts()
    assert prompt =~ "/h/2026-12-06.md"
  end

  test "a restart that names a tool starts the TechLead on it, and with no hand-off it introduces itself",
       %{
         tech_lead: tech_lead
       } do
    Application.put_env(:conductor, :tech_lead_handoffs, nil)
    assert json_response(restart(tech_lead, %{tool: "fake"}), 202)["kept"] == "restart_tech_lead"
    assert [prompt] = tech_lead_starts()
    assert prompt =~ "introduce yourself to the Owner"
  end

  test "a parameter that is not a name gets 422, and keeps no Command", %{tech_lead: tech_lead} do
    assert json_response(restart(tech_lead, %{handoff: 7}), 422)["reason"] ==
             "the Command restart_tech_lead takes handoff, the path of a hand-off, and model and tool, as names"

    assert FakeAISession.calls() == []
  end

  test "a model that the config does not list gets 422 with the listed models", %{
    tech_lead: tech_lead
  } do
    assert json_response(restart(tech_lead, %{model: "gpt"}), 422)["reason"] ==
             "no model named gpt; the models are opus, sonnet"

    assert FakeAISession.calls() == []
  end

  test "an Engineer may not restart the TechLead" do
    # An Engineer token holds while its Card is in Build or Review.
    card = APIRequests.card_in("Build")
    engineer = as(build_conn(), LinuxUserHeader.card_user(card), TokenFiles.engineer(card))

    assert json_response(restart(engineer, %{}), 403)["reason"] ==
             "the Role engineer may not restart_tech_lead"
  end

  test "a second request in the same second of the Clock gets 409, and the TechLead restarts once",
       %{
         tech_lead: tech_lead
       } do
    conn = put_req_header(tech_lead, "content-type", "application/json")
    first = post(conn, "/api/commands/restart_tech_lead", "{}")
    second = post(conn, "/api/commands/restart_tech_lead", "{}")

    assert json_response(first, 202)["kept"] == "restart_tech_lead"

    assert json_response(second, 409)["reason"] ==
             "a restart_tech_lead is kept already in this second"

    Oban.drain_queue(queue: :default)
    assert length(tech_lead_starts()) == 1
  end
end
