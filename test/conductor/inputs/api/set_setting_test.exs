defmodule Conductor.Inputs.API.SetSettingTest do
  # conductor#203: the replies of the Command set_setting, with which the Owner saves runtime Settings such as the
  # Engineer limit, and the TechLead saves one on the Owner's grant (conductor#336). The scenarios of the Cards save
  # through it; this test covers each other reply.
  # Not async: the StateKeeper is a named process.
  use ExUnit.Case, async: false
  import Phoenix.ConnTest
  import Plug.Conn
  import Conductor.Test.APIRequests, only: [as: 3]

  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.Storage.Repo
  alias Conductor.Test.LinuxUserHeader
  alias Conductor.Tokens

  @endpoint ConductorWeb.Endpoint

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)

    {:ok,
     owner: as(build_conn(), LinuxUserHeader.owner(), nil),
     tech_lead: as(build_conn(), LinuxUserHeader.conductor(), Tokens.tech_lead())}
  end

  defp set(conn, params) do
    conn
    |> put_req_header("content-type", "application/json")
    |> post("/api/commands/set_setting", Jason.encode!(params))
  end

  test "the Owner saves Settings, and the reply names all the Settings after the save", %{
    owner: owner
  } do
    assert %{"saved" => saved} =
             json_response(
               set(owner, %{settings: %{max_running_cards: 4, max_engineers: 8}}),
               200
             )

    assert saved == %{
             "max_running_cards" => 4,
             "max_engineers" => 8,
             "rate_up_below" => 10,
             "rate_down_above" => 25,
             "schedulers_per_engineer" => 4,
             "heavy_runs_at_once" => 3
           }

    assert {:ok, %{settings: ^saved}} = StateKeeper.controls()
  end

  test "the TechLead with no grant gets 403, with the line that the Owner writes to grant it", %{
    tech_lead: tech_lead
  } do
    :ok = Conductor.Test.APIRequests.clock_fact()

    assert %{"reason" => reason} =
             json_response(set(tech_lead, %{settings: %{max_running_cards: 6}}), 403)

    assert reason =~ ~s("set max_running_cards to 6")

    # A grant names one Setting, so a save of two Settings names no grant.
    assert %{"reason" => reason} =
             json_response(
               set(tech_lead, %{settings: %{max_running_cards: 3, max_engineers: 4}}),
               403
             )

    assert reason =~ "more than one Setting"
    assert {:ok, %{saved?: false}} = StateKeeper.controls()
  end

  test "the TechLead's tool form takes a whole number only, and saves nothing else", %{
    tech_lead: tech_lead
  } do
    assert %{"reason" => reason} =
             json_response(set(tech_lead, %{setting: "max_running_cards", value: "five"}), 422)

    assert reason =~ "a whole number"

    # A value that is neither text nor a whole number, such as 2.5, gets the same refusal.
    assert %{"reason" => reason} =
             json_response(set(tech_lead, %{setting: "max_running_cards", value: 2.5}), 422)

    assert reason =~ "a whole number"
    assert {:ok, %{saved?: false}} = StateKeeper.controls()
  end

  test "the Owner saves with the tool form too, and needs no grant", %{owner: owner} do
    assert %{"saved" => %{"max_running_cards" => 2}} =
             json_response(set(owner, %{setting: "max_running_cards", value: 2}), 200)
  end

  test "a value that a Setting may not take gets 422 with its reason, and saves nothing", %{
    owner: owner
  } do
    assert %{"reason" => reason} =
             json_response(set(owner, %{settings: %{max_running_cards: 0}}), 422)

    assert reason =~ "max_running_cards: The limit is a whole number from 1 to the maximum, 6."

    assert %{"reason" => reason} =
             json_response(
               set(owner, %{settings: %{rate_up_below: 30, rate_down_above: 20}}),
               422
             )

    assert reason =~ "rate_down_above"
    assert {:ok, %{saved?: false}} = StateKeeper.controls()
  end

  test "a request with no map of Settings gets 422", %{owner: owner} do
    assert %{"reason" => reason} = json_response(set(owner, %{max_running_cards: 2}), 422)
    assert reason =~ "needs the parameter settings"
    assert reason =~ "or the parameters setting and value"
  end

  test "a save that the StateKeeper cannot write gets 503, and changes nothing", %{owner: owner} do
    # The sandbox rolls the drop back when the test ends.
    Repo.query!("DROP TABLE settings")

    ExUnit.CaptureLog.capture_log(fn ->
      assert %{"reason" => reason} =
               json_response(set(owner, %{settings: %{max_running_cards: 2}}), 503)

      assert reason =~ "could not save"
    end)
  end
end
