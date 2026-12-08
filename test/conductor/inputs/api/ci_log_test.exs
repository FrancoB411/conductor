defmodule Conductor.Inputs.API.CILogTest do
  # conductor#341: the reply of the Query ci_log that the scenarios of test/features/conductor_341_test.exs do not
  # reach. The Query is read through the real Endpoint.
  use ExUnit.Case, async: true
  import Phoenix.ConnTest
  import Conductor.Test.APIRequests, only: [as: 3]

  alias Conductor.Test.LinuxUserHeader
  alias Conductor.Tokens

  @endpoint ConductorWeb.Endpoint

  test "a Query ci_log with no Card gets 422" do
    tech_lead = as(build_conn(), LinuxUserHeader.conductor(), Tokens.tech_lead())

    assert %{"reason" => reason} =
             json_response(get(tech_lead, "/api/queries/ci_log", %{}), 422)

    assert reason =~ "needs the parameter card"
  end
end
