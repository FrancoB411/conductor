defmodule Conductor.Check.StateKeeperTimeInAPITest do
  @moduledoc "The check fails on each call of Clock.now/0 in the API (credo/checks/state_keeper_time_in_api.ex)."

  use Credo.Test.Case

  alias Conductor.Check.StateKeeperTimeInAPI

  test "an API module that calls Clock.now/0 through its alias fails, with the module, the call and the line" do
    """
    defmodule Conductor.Inputs.API.Grants do
      alias Conductor.Inputs.Sensors.Clock
      def at, do: Clock.now()
    end
    """
    |> to_source_file("lib/conductor/inputs/api/grants.ex")
    |> run_check(StateKeeperTimeInAPI)
    |> assert_issue(fn issue ->
      assert issue.line_no == 3
      assert issue.trigger == "Conductor.Inputs.Sensors.Clock.now"
      assert issue.message =~ "Conductor.Inputs.API.Grants"
    end)
  end

  test "the API's read of StateKeeper.now/0, and a Sensor that calls Clock.now/0, pass" do
    """
    defmodule Conductor.Inputs.API.Grants do
      def at, do: Conductor.Runtime.StateKeeper.now()
    end
    """
    |> to_source_file("lib/conductor/inputs/api/grants.ex")
    |> run_check(StateKeeperTimeInAPI)
    |> refute_issues()

    """
    defmodule Conductor.Inputs.Sensors.Refusals do
      def at, do: Conductor.Inputs.Sensors.Clock.now()
    end
    """
    |> to_source_file("lib/conductor/inputs/sensors/refusals.ex")
    |> run_check(StateKeeperTimeInAPI)
    |> refute_issues()
  end
end
