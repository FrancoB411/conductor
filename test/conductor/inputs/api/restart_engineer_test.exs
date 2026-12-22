defmodule Conductor.Inputs.API.RestartEngineerTest do
  # conductor#212: the replies of the Command restart_engineer that the scenarios do not reach, and the text that each
  # TechLead session gets at its start. conductor#672: the Engineer limit bounds every start, also a restart.
  # Not async: the StateKeeper, the test GitHost and the test Engineer are named processes.
  use ExUnit.Case, async: false
  import Phoenix.ConnTest
  import Plug.Conn
  import ExUnit.CaptureLog, only: [with_log: 1]
  import Conductor.BoardActions, only: [drag_into_build: 1]
  import Conductor.Test.APIRequests, only: [as: 3, save_settings: 2]

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.Core.Facts.BuildOrder
  alias Conductor.FakeAISession
  alias Conductor.Inputs.Sensors.Clock
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.Storage.Repo
  alias Conductor.Test.APIRequests
  alias Conductor.Test.LinuxUserHeader
  alias Conductor.Test.TokenFiles
  alias Conductor.Tokens

  @endpoint ConductorWeb.Endpoint

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    # The API reads the time from the StateKeeper (conductor#126).
    :ok = APIRequests.clock_fact()
    start_supervised!(Fake)
    start_supervised!(FakeAISession)

    {:ok,
     owner: as(build_conn(), LinuxUserHeader.owner(), nil),
     tech_lead: as(build_conn(), LinuxUserHeader.conductor(), Tokens.tech_lead())}
  end

  # A Card in `column`, which the test GitHost holds too: the restart reads the Card's text (conductor#260).
  defp card_in(column) do
    card = APIRequests.card_in(column)
    Fake.add_card(card)
    card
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
    for c <- [card, other], do: FakeAISession.start(c, "The first prompt.")

    assert json_response(restart(tech_lead, %{card: card, model: "opus"}), 202) == %{
             "kept" => "restart_engineer",
             "card" => card
           }

    assert FakeAISession.stops() == [card]
    assert {:model, card, "opus"} in FakeAISession.calls()
    assert FakeAISession.running?(card) and FakeAISession.running?(other)
  end

  test "a model that the config does not list gets 422 with the listed models, and keeps no Command",
       %{owner: owner} do
    card = card_in("Build")

    assert %{"error" => "unprocessable", "reason" => reason} =
             json_response(restart(owner, %{card: card, model: "gpt"}), 422)

    assert reason == "no model named gpt; the models are opus, sonnet"
    assert FakeAISession.calls() == []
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

    assert FakeAISession.calls() == []
  end

  test "a request with no Card, or with a model that is no name, gets 422", %{owner: owner} do
    assert json_response(restart(owner, %{model: "opus"}), 422)["reason"] =~
             "the Command restart_engineer needs the parameter card"

    assert json_response(restart(owner, %{card: card_in("Build"), model: 7}), 422)["reason"] =~
             "the Command restart_engineer needs the parameter card"
  end

  test "a second request in the same second gets 409, and the Engineer restarts once", %{
    owner: owner
  } do
    card = card_in("Build")
    FakeAISession.start(card, "The first prompt.")

    {first, second} = two_requests_in_one_second(owner, %{card: card})
    assert json_response(first, 202)["kept"] == "restart_engineer"

    assert json_response(second, 409)["reason"] ==
             "a restart_engineer of #{card} is kept already in this second"

    Oban.drain_queue(queue: :default)
    assert FakeAISession.stops() == [card]
  end

  # Two requests whose fingerprints hold the same second of the Clock. A pair that crosses into the next second
  # gets two kept Commands, so the helper drops that pair's jobs and sends a new pair.
  defp two_requests_in_one_second(conn, params) do
    second = Clock.now()
    first = post_json(conn, "/api/commands/restart_engineer", params)
    other = post_json(conn, "/api/commands/restart_engineer", params)

    if Clock.now() == second do
      {first, other}
    else
      Repo.delete_all(Oban.Job)
      two_requests_in_one_second(conn, params)
    end
  end

  # conductor#672: the Engineer limit bounds every start. `running` runs, and a pass of the Engineers Sensor sees it;
  # the Engineer of `card` does not run.
  defp one_runs(owner, limit) do
    save_settings(owner, %{"max_running_cards" => limit})
    [running, card] = [card_in("Build"), card_in("Build")]
    FakeAISession.start(running, "The first prompt.")

    # The first Board read, of no Build order, as before: the Engineers Sensor sends no Fact before it (conductor#689).
    :ok = StateKeeper.update(%BuildOrder{order: []})
    StopsPass.run(DateTime.utc_now())
    Oban.drain_queue(queue: :default)
    {running, card}
  end

  test "at a full limit, a restart of a Card whose Engineer does not run gets 409 and starts nothing",
       %{
         owner: owner,
         tech_lead: tech_lead
       } do
    {_running, card} = one_runs(owner, 1)
    starts = FakeAISession.starts()

    assert json_response(restart(tech_lead, %{card: card}), 409)["reason"] ==
             "the Engineer limit of 1 is full, and no Engineer of #{card} runs: #{card} waits in no Build queue, " <>
               "so send restart_engineer again when an Engineer ends"

    assert FakeAISession.starts() == starts
    refute FakeAISession.running?(card)
  end

  test "at a full limit, the refusal names the place of the Card in the Build queue", %{
    owner: owner,
    tech_lead: tech_lead
  } do
    save_settings(owner, %{"max_running_cards" => 1})
    [top, next, card] = for _n <- 1..3, do: "conductor##{System.unique_integer([:positive])}"
    Enum.each([top, next, card], &Fake.add_card/1)
    Fake.set_order("Build", [top, next, card])
    Enum.each([top, next, card], &drag_into_build/1)
    assert FakeAISession.starts() == [top]

    assert json_response(restart(tech_lead, %{card: card}), 409)["reason"] =~
             "#{card} waits in the Build queue at place 2, and Conductor starts its Engineer in its turn"

    assert FakeAISession.starts() == [top]
  end

  test "when Conductor cannot count the running Engineers, a restart gets 503 and starts nothing",
       %{
         tech_lead: tech_lead
       } do
    card = card_in("Build")

    # A failed read of the Settings (`EngineerQueue.room/3`). The sandbox rolls the drop back when the test ends.
    Repo.query!("DROP TABLE settings")

    {reply, _log} =
      with_log(fn ->
        post_json(tech_lead, "/api/commands/restart_engineer", %{card: card})
      end)

    assert json_response(reply, 503)["reason"] ==
             "Conductor could not count the running Engineers, so it restarts no Engineer of #{card}; try again"

    assert FakeAISession.calls() == []
  end

  test "at a full limit, a restart of a running Engineer runs: it ends one session and starts one",
       %{
         owner: owner,
         tech_lead: tech_lead
       } do
    {running, _card} = one_runs(owner, 1)

    assert json_response(restart(tech_lead, %{card: running}), 202)["kept"] == "restart_engineer"
    assert FakeAISession.stops() == [running]
    assert FakeAISession.running?(running)
  end

  test "with a free slot, a restart of a Card whose Engineer does not run starts its Engineer", %{
    owner: owner,
    tech_lead: tech_lead
  } do
    {running, card} = one_runs(owner, 2)

    assert json_response(restart(tech_lead, %{card: card}), 202)["kept"] == "restart_engineer"
    assert FakeAISession.running?(card) and FakeAISession.running?(running)
  end

  test "an Engineer may not restart an Engineer, not even its own" do
    card = card_in("Build")
    engineer = as(build_conn(), LinuxUserHeader.card_user(card), TokenFiles.engineer(card))

    assert json_response(restart(engineer, %{card: card}), 403)["reason"] ==
             "the Role engineer may not restart_engineer on #{card}"
  end

  test "each TechLead session gets the Command, the models and the tools at its start", %{
    tech_lead: tech_lead
  } do
    path = Enum.join(["", "api", "hooks", "session_start"], "/")

    assert %{"hookSpecificOutput" => %{"additionalContext" => text}} =
             json_response(post_json(tech_lead, path, %{}), 200)

    # conductor#311: the TechLead calls the Command as a tool, and its prompt names no route of the API.
    # conductor#595: the text of the tool itself says how to use it, so the prompt names it once, with its choices.
    refute text =~ "/api/"
    assert text =~ "The models of `restart_engineer`: `opus`, `sonnet`. Its tools: `fake`."
  end
end
