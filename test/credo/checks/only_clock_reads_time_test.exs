defmodule Conductor.Check.OnlyClockReadsTimeTest do
  @moduledoc "The check fails on each read of the system clock outside the Clock (credo/checks/only_clock_reads_time.ex)."

  use Credo.Test.Case

  alias Conductor.Check.OnlyClockReadsTime

  test "a Core module that calls DateTime.utc_now/0 fails, with the module, the call and the line" do
    """
    defmodule Conductor.Core.Card do
      def stamp, do: DateTime.utc_now()
    end
    """
    |> to_source_file("lib/conductor/core/card.ex")
    |> run_check(OnlyClockReadsTime)
    |> assert_issue(fn issue ->
      assert issue.line_no == 2
      assert issue.trigger == "DateTime.utc_now"
      assert issue.message =~ "Conductor.Core.Card"
    end)
  end

  test "a read through an alias, a capture and an Erlang call fail" do
    """
    defmodule Conductor.Core.Times do
      alias DateTime, as: D
      def a, do: D.utc_now()
      def b, do: &System.os_time/0
      def c, do: :erlang.system_time()
    end
    """
    |> to_source_file("lib/conductor/core/times.ex")
    |> run_check(OnlyClockReadsTime)
    |> assert_issues(fn issues ->
      assert Enum.map(issues, & &1.line_no) |> Enum.sort() == [3, 4, 5]
    end)
  end

  test "the Clock, a module with no clock read, and a file outside lib/, pass" do
    """
    defmodule Conductor.Inputs.Sensors.Clock do
      def now, do: DateTime.utc_now()
    end

    defmodule Conductor.Core.Card do
      def later(%DateTime{} = at), do: DateTime.add(at, 1)
    end
    """
    |> to_source_file("lib/conductor/inputs/sensors/clock.ex")
    |> run_check(OnlyClockReadsTime)
    |> refute_issues()

    "defmodule T do\n  def t, do: DateTime.utc_now()\nend\n"
    |> to_source_file("test/t_test.exs")
    |> run_check(OnlyClockReadsTime)
    |> refute_issues()
  end
end
