defmodule Conductor.Inputs.API.RestartEngineerTest do
  # conductor#212: the replies of the Command restart_engineer that the scenarios do not reach, and the text that each
  # TechLead session gets at its start.
  # Not async: the StateKeeper and the test Engineer are named processes.
  use ExUnit.Case, async: false
  import Phoenix.ConnTest
  import Plug.Conn
  import Conductor.Test.APIRequests, only: [as: 3, card_in: 1]

  alias Conductor.FakeEngineer
  alias Conductor.Test.LinuxUserHeader
  alias Conductor.Test.TokenFiles
  alias Conductor.Tokens

  @endpoint ConductorWeb.Endpoint

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    start_supervised!(FakeEngineer)

    {:ok,
     owner: as(build_conn(), LinuxUserHeader.owner(), nil),
     tech_lead: as(build_conn(), LinuxUserHeader.conductor(), Tokens.tech_lead())}
  end

  defp post_json(conn, path, params) do
    conn
    |> put_req_header("content-type", "application/json")
    |> post(path, Jason.encode!(params))
  end

  defp restart(conn, params) do
    reply = post_json(conn, "/api/commands/restart_engineer", params)
    Oban.drain_queue(queue: :default)
    reply
  end

  test "the TechLead restarts the Engineer of a Card in Review, and only that Engineer", %{
    tech_lead: tech_lead
  } do
    card = card_in("Review")
    other = card_in("Build")
    for c <- [card, other], do: FakeEngineer.start(c, "The first prompt.")

    assert json_response(restart(tech_lead, %{card: card, model: "opus"}), 202) == %{
             "kept" => "restart_engineer",
             "card" => card
           }

    assert FakeEngineer.stops() == [card]
    assert {:model, card, "opus"} in FakeEngineer.calls()
    assert FakeEngineer.running?(card) and FakeEngineer.running?(other)
  end

  test "a model that the config does not list gets 422 with the listed models, and keeps no Command",
       %{owner: owner} do
    card = card_in("Build")

    assert %{"error" => "unprocessable", "reason" => reason} =
             json_response(restart(owner, %{card: card, model: "gpt"}), 422)

    assert reason == "no model named gpt; the models are opus, sonnet"
    assert FakeEngineer.calls() == []
  end

  test "a tool that the config does not list gets 422 with the listed tools", %{owner: owner} do
    card = card_in("Build")

    assert json_response(restart(owner, %{card: card, tool: "hermes"}), 422)["reason"] ==
             "no tool named hermes; the tools are fake"
  end

  test "a Card in neither Build nor Review gets 409: it has no Engineer", %{owner: owner} do
    card = card_in("Done")

    assert json_response(restart(owner, %{card: card}), 409)["reason"] ==
             "#{card} is in neither Build nor Review, so it has no Engineer"

    assert FakeEngineer.calls() == []
  end

  test "a request with no Card, or with a model that is no name, gets 422", %{owner: owner} do
    assert json_response(restart(owner, %{model: "opus"}), 422)["reason"] =~
             "the Command restart_engineer needs the parameter card"

    assert json_response(restart(owner, %{card: card_in("Build"), model: 7}), 422)["reason"] =~
             "the Command restart_engineer needs the parameter card"
  end

  test "an Engineer may not restart an Engineer, not even its own" do
    card = card_in("Build")
    engineer = as(build_conn(), LinuxUserHeader.conductor(), TokenFiles.engineer(card))

    assert json_response(restart(engineer, %{card: card}), 403)["reason"] ==
             "the Role engineer may not restart_engineer on #{card}"
  end

  test "each TechLead session gets the Command, the models and the tools at its start", %{
    tech_lead: tech_lead
  } do
    path = Enum.join(["", "api", "hooks", "session_start"], "/")

    assert %{"hookSpecificOutput" => %{"additionalContext" => text}} =
             json_response(post_json(tech_lead, path, %{}), 200)

    assert text =~ "POST /api/commands/restart_engineer"
    assert text =~ "The models: `opus`, `sonnet`. The tools: `fake`."
  end
end
