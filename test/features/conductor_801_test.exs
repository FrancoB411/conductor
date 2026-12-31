defmodule Conductor.Features.Conductor801Test do
  # conductor#801: Conductor judges the processors of a machine by their busy share over 30 minutes, not by the load of
  # Linux, which jumps with no more work.
  # The Capacity Sensor reads through the real Adapter. A plug stands in for the store: it has the load and the busy
  # share of the machine, and answers with the one that the query names, averaged over the time that the query names.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper is a named process, and the test changes the store in the app's config.
  use Cabbage.Feature, async: false, file: "conductor-801.feature"

  alias Conductor.Adapters.MetricsStore.Store
  alias Conductor.BoardActions
  alias Conductor.Inputs.Sensors.Capacity
  alias Conductor.StateKeeperReads

  @server %{"host" => "dendral-server"}
  @disk %{"host" => "dendral-server", "device" => "/dev/sda1", "mountpoint" => "/"}

  setup tags do
    # `setup_sandbox/1` restarts the StateKeeper, so no signal of another test is left.
    Conductor.DataCase.setup_sandbox(tags)
    {:ok, _card} = BoardActions.start_board()
    :ok
  end

  # Scenario: The load jumps and the processors have room

  defgiven ~r/^a machine whose load is 2 for each CPU thread and whose processors are 40% busy\z/,
           _,
           _context do
    answer(Store.line(40, 40), Store.line(0.8, 2))
  end

  # Scenario: The processors are busy for 30 minutes

  defgiven ~r/^a machine whose processors were 95% busy on average for 30 minutes\z/,
           _,
           _context do
    answer(busy([90, 100, 90, 100, 90, 100]), Store.line(0.1, 0.1))
  end

  defthen ~r/^the to-do list names the machine, the value and the limit of 90%\z/, _, _context do
    assert [%{waits_on: "dendral-server processors at 95% of 90% (106% of budget)"}] =
             StateKeeperReads.capacity_items(:tech_lead)

    :ok
  end

  # Scenario: A CI run keeps the processors busy for a short time

  defgiven ~r/^a machine whose processors were 95% busy for 10 minutes and 10% busy for the 20 minutes before\z/,
           _,
           _context do
    answer(busy([10, 10, 10, 10, 95, 95]), Store.line(0.1, 0.1))
  end

  # Each scenario

  defwhen ~r/^Conductor reads the capacity signals\z/, _, _context do
    assert Capacity.read() == :ok
    :ok
  end

  defthen ~r/^the to-do list has no warning about its processors\z/, _, _context do
    # The Sensor read the processors, and the list contains nothing.
    assert %{state: :ok} = StateKeeperReads.capacity()["dendral-server processors"]
    assert StateKeeperReads.capacity_items(:tech_lead) == []
    :ok
  end

  # The processors were 10% busy for 24 hours, up to the newest `shares`, one for each 5 minutes.
  defp busy(shares) do
    {before, newest} = Enum.split(Store.line(10, 10), -length(shares))
    before ++ Enum.zip_with(newest, shares, fn {at, _value}, share -> {at, share} end)
  end

  defp answer(cpu, load),
    do:
      Store.answer([
        {:cpu, @server, cpu},
        {:load, @server, load},
        {:memory, @server, Store.line(10, 10)},
        {:disk, @disk, Store.line(10, 10)}
      ])
end
