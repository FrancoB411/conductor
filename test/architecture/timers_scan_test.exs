defmodule Conductor.Architecture.TimersScanTest do
  @moduledoc """
  Each timer of lib/ has one entry with its kind in the timer scan, test/support/gap_scan/timers.ex (conductor#209;
  guides/architecture/loop-and-state.md, section 6). The failure names the module, the function, the call and the
  line of each timer with no entry, and each entry with no timer.
  """

  use ExUnit.Case, async: true

  alias Conductor.GapScan.Timers

  @kinds [:due_time, :poll_loop, :display_refresh, :wait_in_action]

  test "each timer of lib/ has an entry, and each entry has a timer" do
    assert Timers.check() == :ok
  end

  test "each entry has one kind of the table of section 6, and a kept timer gives its reason" do
    for {key, kind} <- Timers.entries() do
      assert kind in @kinds or
               match?({:kept, reason} when is_binary(reason) and reason != "", kind),
             "#{inspect(key)} has no kind of guides/architecture/loop-and-state.md, section 6: #{inspect(kind)}"
    end
  end

  test "the scan finds each kind of timer call, and an entry with no timer fails" do
    source = """
    defmodule Conductor.Runtime.Ticks do
      def a, do: :timer.send_interval(1_000, :tick)
      def b(pid), do: :erlang.start_timer(10, pid, :due)
      def c(task), do: Task.yield(task, 100)
      def d do
        receive do
          :go -> :ok
        after
          0 -> :empty
        end
      end
      def e, do: Process.sleep(10)
    end
    """

    stale = {"Conductor.Gone", "f/0", "Process.sleep", nil}

    assert {:error, message} =
             Timers.check([{"lib/ticks.ex", source}], %{stale => :wait_in_action})

    for found <- [
          "lib/ticks.ex:2: Conductor.Runtime.Ticks, a/0: :timer.send_interval with :tick",
          "lib/ticks.ex:3: Conductor.Runtime.Ticks, b/1: :erlang.start_timer with :due",
          "lib/ticks.ex:4: Conductor.Runtime.Ticks, c/1: Task.yield",
          "lib/ticks.ex:6: Conductor.Runtime.Ticks, d/0: receive after",
          "lib/ticks.ex:12: Conductor.Runtime.Ticks, e/0: Process.sleep",
          "Entry with no timer: " <> inspect(stale)
        ] do
      assert message =~ found
    end
  end
end
