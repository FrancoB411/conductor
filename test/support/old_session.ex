defmodule Conductor.Test.OldSession do
  @moduledoc """
  A child process that stands in for a process of an old Conductor session, for the old-session test of
  test/conductor/start_test.exs and the scenario of conductor#445.

  The child waits for one line of input, so it is still alive when the test reads its process number: a child that
  exits at once can close its port before `Port.info/2` reads it, and then the number is `nil` (conductor#445).
  """

  import ExUnit.Assertions, only: [assert_receive: 2]

  @doc "Starts the child, and gives its port and its process number, read while the child waits."
  @spec child_that_waits() :: {port(), non_neg_integer()}
  def child_that_waits do
    port =
      Port.open({:spawn_executable, System.find_executable("sh")}, [
        :binary,
        :exit_status,
        args: ["-c", "read line"]
      ])

    {:os_pid, pid} = Port.info(port, :os_pid)
    {port, pid}
  end

  # A loaded CI runner can take more than the default 100 ms to end `sh` (conductor#529).
  @exit_wait_ms 5_000

  @doc "Sends the line, so the child exits, and waits up to 5 seconds until it exited 0."
  @spec end_child(port()) :: :ok
  def end_child(port) do
    Port.command(port, "go\n")
    assert_receive {^port, {:exit_status, 0}}, @exit_wait_ms
    :ok
  end
end
