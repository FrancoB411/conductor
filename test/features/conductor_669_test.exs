defmodule Conductor.Features.Conductor669Test do
  # conductor#669: Conductor reads each capacity signal against its budget, warns the TechLead at 80% of it, and tells
  # the Owner only past it. The app's loop of the Capacity Sensor ticks in manual mode, and reads through the real
  # Adapter. A plug stands in for the store, and answers in the form of the recorded answers. The Owner and the TechLead
  # read their lists through the to-do Query of the StateKeeper.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper is a named process, and the test changes the store in the app's config.
  use Cabbage.Feature, async: false, file: "conductor-669.feature"

  # The failed reads log their error.
  @moduletag :capture_log

  alias Conductor.Adapters.Activepieces.Flow
  alias Conductor.Adapters.MetricsStore.Store
  alias Conductor.BoardActions
  alias Conductor.Core.Capacity
  alias Conductor.Inputs.SensorLoops
  alias Conductor.Runtime.StateKeeper
  alias Conductor.StateKeeperReads

  @server %{"host" => "dendral-server"}
  @disk %{"host" => "dendral-server", "device" => "/dev/sda1", "mountpoint" => "/"}

  setup tags do
    # `setup_sandbox/1` restarts the StateKeeper, so no signal of another test is left.
    Conductor.DataCase.setup_sandbox(tags)
    {:ok, _card} = BoardActions.start_board()
    {:ok, %{loop: SensorLoops.start(:capacity, 5_000)}}
  end

  # Scenario: The server's memory nears its budget

  defgiven ~r/^the budget of the server's used memory is 85%\z/, _, _context do
    assert Capacity.budget(:memory) == 85
    :ok
  end

  defgiven ~r/^the store of card conductor#668 shows the server at 70% used\z/, _, _context do
    answer([{:memory, @server, Store.line(70, 70)}])
  end

  defwhen ~r/^the Capacity Sensor reads the store\z/, _, %{loop: loop} do
    Flow.with_flow(fn ->
      assert read(loop) == {:ok, :normal}
      Oban.drain_queue(queue: :default)
    end)

    :ok
  end

  defthen ~r/^the TechLead's to-do list holds one item "(?<words>.+)"\z/, %{words: words}, _ do
    assert [%{waits_on: ^words}] = StateKeeperReads.capacity_items(:tech_lead)
    :ok
  end

  defthen ~r/^the Owner's list holds no item for it\z/, _, _context do
    assert StateKeeperReads.capacity_items(:owner) == []
    refute_received {:alert_flow_got, _message}
    :ok
  end

  # Scenario: A trend crosses the budget

  defgiven ~r/^the server's disk was 40% used 24 hours ago and is 66% used now, under 80% of its budget of 85%\z/,
           _,
           _context do
    assert Capacity.budget(:disk) == 85
    answer([{:disk, @disk, Store.line(40, 66)}])
  end

  defthen ~r/^the TechLead's list holds an item that says the disk reaches 85% in about 18 hours\z/,
          _,
          _context do
    assert [%{waits_on: words}] = StateKeeperReads.capacity_items(:tech_lead)
    assert words =~ "dendral-server disk / at 66% of 85%"
    assert words =~ "reaches 85% in about 18 hours"
    :ok
  end

  # Scenario: A signal passes its budget

  defgiven ~r/^the server's swap is 80% used and its budget is 50%\z/, _, _context do
    assert Capacity.budget(:swap) == 50
    answer([{:swap, @server, Store.line(80, 80)}])
  end

  defthen ~r/^the Owner's list holds one item for it, and Conductor sends the Owner one message for it\z/,
          _,
          _context do
    assert [%{waits_on: "dendral-server swap at 80% of 50% (160% of budget)"}] =
             StateKeeperReads.capacity_items(:owner)

    assert StateKeeperReads.capacity_items(:tech_lead) == []
    assert_received {:alert_flow_got, %{"subject" => subject, "text" => text}}
    assert subject =~ "dendral-server swap"
    assert text =~ "at 80% of 50%"
    refute_received {:alert_flow_got, _message}
    :ok
  end

  defthen ~r/^a second read with the same value sends no second message\z/, _, %{loop: loop} do
    Flow.with_flow(fn ->
      assert read(loop) == {:ok, :normal}
      Oban.drain_queue(queue: :default)
    end)

    refute_received {:alert_flow_got, _message}
    assert [_one] = StateKeeperReads.capacity_items(:owner)
    :ok
  end

  # Scenario: The signal falls back

  defgiven ~r/^a warning item for the server's memory\z/, _, %{loop: loop} do
    answer([{:memory, @server, Store.line(70, 70)}])
    assert read(loop) == {:ok, :normal}
    assert [%{signal: "dendral-server memory"}] = StateKeeperReads.capacity_items(:tech_lead)
    :ok
  end

  defwhen ~r/^a read shows the memory under 75% of its budget and no trend that crosses it\z/,
          _,
          %{loop: loop} do
    # 75% of 85% is 63.75%.
    answer([{:memory, @server, Store.line(70, 63)}])
    assert read(loop) == {:ok, :normal}
    :ok
  end

  defthen ~r/^the item leaves the TechLead's list\z/, _, _context do
    assert StateKeeperReads.capacity_items(:tech_lead) == []
    :ok
  end

  # Scenario: The store does not answer

  defgiven ~r/^the store does not answer two reads in a row\z/, _, %{loop: loop} do
    Store.down()
    for _read <- 1..2, do: assert({:ok, {:shutdown, _why}} = read(loop))
    :ok
  end

  defwhen ~r/^the Capacity Sensor reads it again and fails\z/, _, %{loop: loop} do
    assert {:ok, {:shutdown, _why}} = read(loop)
    :ok
  end

  defthen ~r/^the Owner's list holds the item "(?<words>.+)", as for any Sensor\z/,
          %{words: words},
          _context do
    {:ok, items} = StateKeeper.to_do(:owner)

    assert [%{waits_on: ^words, sensor: :capacity, failures: 3}] =
             for(%{cause: "sensor-unreachable"} = item <- items, do: item)

    :ok
  end

  # The TechLead's answer of 2026-12-25: a signal with no data must not look healthy.
  test "a machine that sends no count of its CPU threads gives one item on the TechLead's list",
       %{
         loop: loop
       } do
    Store.answer([{:memory, @server, Store.line(10, 10)}, {:disk, @disk, Store.line(10, 10)}])
    for _read <- 1..2, do: assert(read(loop) == {:ok, :normal})

    assert [%{waits_on: "dendral-server load has no data" <> _}] =
             StateKeeperReads.capacity_items(:tech_lead)

    assert StateKeeperReads.capacity_items(:owner) == []
  end

  # The store holds `signals`, and a healthy signal of each other kind that a machine has.
  defp answer([{kind, _labels, _samples}] = signals) do
    healthy =
      for {other, labels, value} <- [
            {:memory, @server, 10},
            {:disk, @disk, 10},
            {:load, @server, 0.1}
          ],
          other != kind,
          do: {other, labels, Store.line(value, value)}

    Store.answer(signals ++ healthy)
  end

  # Ticks the loop once, and waits until the StateKeeper has the Facts of the read.
  defp read(loop) do
    result = Periodic.Test.sync_tick(loop, 10_000)
    _state = :sys.get_state(loop)
    _state = :sys.get_state(StateKeeper)
    result
  end
end
