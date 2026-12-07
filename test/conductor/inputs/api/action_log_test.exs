defmodule Conductor.Inputs.API.ActionLogTest do
  # conductor#59: the replies of the query action_log that the scenarios do not reach. The log is read through the real
  # Endpoint, with the tokens of each Role.
  # Not async: the StateKeeper is a named process.
  use ExUnit.Case, async: false
  import Phoenix.ConnTest
  import Conductor.Test.APIRequests, only: [as: 3, card_in: 1]

  alias Conductor.Runtime.StateKeeper
  alias Conductor.Test.LinuxUserHeader
  alias Conductor.Test.TokenFiles
  alias Conductor.Tokens

  @endpoint ConductorWeb.Endpoint

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    # Each entry of the Action log gets the time of the last Clock Fact.
    :ok = Conductor.Test.APIRequests.clock_fact()
  end

  defp action_log(conn, params), do: get(conn, "/api/queries/action_log", params)

  test "the Owner and the TechLead read the log of a Card, oldest first" do
    card = "conductor##{System.unique_integer([:positive])}"

    for reason <- ["First reason.", "Second reason."] do
      :ok =
        StateKeeper.log_action(%{
          card: card,
          command: "start_engineer",
          reason: reason,
          result: "done"
        })
    end

    owner = as(build_conn(), LinuxUserHeader.owner(), nil)
    tech_lead = as(build_conn(), LinuxUserHeader.conductor(), Tokens.tech_lead())

    for caller <- [owner, tech_lead] do
      assert %{"card" => ^card, "actions" => [first, second]} =
               json_response(action_log(caller, %{card: card}), 200)

      assert %{"command" => "start_engineer", "reason" => "First reason.", "result" => "done"} =
               first

      assert second["reason"] == "Second reason."
    end
  end

  test "an Engineer may not read the log, even of its own Card" do
    # An Engineer token holds only while its Card is in Build or Review.
    card = card_in("Build")
    engineer = as(build_conn(), LinuxUserHeader.card_user(card), TokenFiles.engineer(card))
    assert %{"reason" => reason} = json_response(action_log(engineer, %{card: card}), 403)
    assert reason == "the Role engineer may not read_action_log on #{card}"
  end

  test "a query with no Card gets 422" do
    tech_lead = as(build_conn(), LinuxUserHeader.conductor(), Tokens.tech_lead())
    assert %{"reason" => reason} = json_response(action_log(tech_lead, %{}), 422)
    assert reason =~ "needs the parameter card"
  end
end
