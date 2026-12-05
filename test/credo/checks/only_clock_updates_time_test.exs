defmodule Conductor.Check.OnlyClockUpdatesTimeTest do
  @moduledoc """
  The check fails on each place outside the Clock that sets the StateKeeper's time
  (credo/checks/only_clock_updates_time.ex).
  """

  use Credo.Test.Case

  alias Conductor.Check.OnlyClockUpdatesTime

  test "a call of StateKeeper.update_time/1 outside the Clock fails, with the module, the call and the line" do
    """
    defmodule Conductor.Runtime.Deploy do
      alias Conductor.Runtime.StateKeeper
      def tick(at), do: StateKeeper.update_time(at)
    end
    """
    |> to_source_file("lib/conductor/runtime/deploy.ex")
    |> run_check(OnlyClockUpdatesTime)
    |> assert_issue(fn issue ->
      assert issue.line_no == 3
      assert issue.trigger == "Conductor.Runtime.StateKeeper.update_time"
      assert issue.message =~ "Conductor.Runtime.Deploy"
    end)
  end

  test "a Clock Fact built outside the Clock fails, through an alias too" do
    """
    defmodule Conductor.Inputs.Sensors.Board do
      alias Conductor.Core.Facts.Clock, as: Time
      alias Conductor.Runtime.StateKeeper
      def read(at), do: StateKeeper.update(%Time{now: at})
    end
    """
    |> to_source_file("lib/conductor/inputs/sensors/board.ex")
    |> run_check(OnlyClockUpdatesTime)
    |> assert_issue(fn issue ->
      assert issue.line_no == 4
      assert issue.message =~ "builds a Clock Fact"
    end)
  end

  test "the Clock, and a file outside lib/, pass" do
    """
    defmodule Conductor.Inputs.Sensors.Clock do
      alias Conductor.Core.Facts.Clock
      alias Conductor.Runtime.StateKeeper
      def read, do: StateKeeper.update_time(%Clock{now: DateTime.from_unix!(0)})
    end
    """
    |> to_source_file("lib/conductor/inputs/sensors/clock.ex")
    |> run_check(OnlyClockUpdatesTime)
    |> refute_issues()

    "defmodule T do\n  def t, do: Conductor.Runtime.StateKeeper.update_time(~U[2026-12-05 12:00:00Z])\nend\n"
    |> to_source_file("test/t_test.exs")
    |> run_check(OnlyClockUpdatesTime)
    |> refute_issues()
  end
end
