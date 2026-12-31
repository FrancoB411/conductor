defmodule Conductor.Inputs.Sensors.CapacityTest do
  @moduledoc """
  The Capacity Sensor and its Adapter (conductor#669), against the recorded real answers of the store, and against a
  stand-in for the states that no recording holds.
  """

  # Not async: the StateKeeper is a named process, and the test changes the store in the app's config.
  use ExUnit.Case, async: false

  import ExUnit.CaptureLog, only: [capture_log: 1]

  alias Conductor.Adapters.MetricsStore
  alias Conductor.Adapters.MetricsStore.Store
  alias Conductor.BoardActions
  alias Conductor.Inputs.Sensors.Capacity
  alias Conductor.Inputs.Sensors.Capacity.Queries
  alias Conductor.StateKeeperReads
  alias Req.Test

  @host %{"host" => "server"}

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    {:ok, _card} = BoardActions.start_board()
    :ok
  end

  defp read do
    assert Capacity.read() == :ok
    StateKeeperReads.capacity()
  end

  defp with_data(signals), do: for({id, %{state: state}} <- signals, state != :no_data, do: id)

  defp disk(device, mountpoint),
    do:
      {:disk, %{"host" => "server", "device" => device, "mountpoint" => mountpoint},
       Store.line(10, 10)}

  test "Interfaces: the recorded answers give each kind of signal of the two machines" do
    signals = Store.with_recording("metrics_store_range", &read/0)

    for host <- ["Workstation-1", "dendral-server"],
        kind <- ["memory", "swap", "disk /", "processors"],
        do: assert(Map.has_key?(signals, "#{host} #{kind}"), "no #{host} #{kind}")

    # No signal misses its data.
    assert for({id, %{state: :no_data}} <- signals, do: id) == []

    assert Enum.any?(signals, fn {id, _entry} ->
             id =~ ~r/^dendral-server container .+ memory\z/
           end)

    # A mount in memory is no disk, a second mount point of a disk is no second signal, and the Card bounds one read.
    refute Enum.any?(signals, fn {id, _entry} -> id =~ "/run" or id =~ "/mnt/wslg" end)
    assert map_size(signals) <= 30

    # On 2026-12-30 the server's swap was 69% used, past its budget of 50%.
    assert %{state: :over} = signals["dendral-server swap"]
  end

  test "the container signal reads the memory that the kernel cannot free (conductor#772)" do
    query = Queries.all()[:container]
    assert query =~ "container_memory_rss"
    refute query =~ "working_set"
  end

  test "the processors are judged by their busy share, and never by the load (conductor#801)" do
    for load <- [0.1, 2, 50] do
      Store.answer([{:load, @host, Store.line(0.1, load)}, {:cpu, @host, Store.line(20, 85)}])
      assert %{"server processors" => %{state: :ok}} = signals = read()
      assert with_data(signals) == ["server processors"]
    end
  end

  test "the processors give a value only while their machine sends samples (conductor#801)" do
    # The store gives an average of 30 minutes for 30 minutes after the last sample, and `and` ends it with that sample.
    assert Queries.all()[:cpu] =~ ~r/\[30m\]\) and node_cpu_seconds_total\{mode="idle"\}/
  end

  test "Many: a disk with two mount points is one signal, by its shortest mount point" do
    Store.answer([
      disk("/dev/sda1", "/mnt/copy"),
      disk("/dev/sda1", "/"),
      disk("/dev/sdb", "/data")
    ])

    assert with_data(read()) == ["server disk /", "server disk /data"]
  end

  test "a container that ended leaves, and a machine that sends nothing any more keeps its signals" do
    ended = Enum.filter(Store.line(80, 80), fn {at, _value} -> at < Store.now() - 600 end)
    container = &{:container, %{"host" => "server", "name" => &1}, &2}

    Store.answer([
      container.("old", ended),
      container.("new", Store.line(80, 80)),
      {:memory, %{"host" => "down"}, ended}
    ])

    assert with_data(read()) == ["down memory", "server container new memory"]
  end

  test "Zero: a store with no signal is a failed read, and the signals stay as they were" do
    Store.answer([{:memory, @host, Store.line(70, 70)}])
    before = read()
    Store.answer([])

    log =
      capture_log(fn ->
        assert {:error, "the metrics store holds no capacity signal" <> _} = Capacity.read()
      end)

    assert log =~ "The Capacity Sensor could not read"
    assert StateKeeperReads.capacity() == before
  end

  describe "last_day/1" do
    test "Interfaces: a value that is no number is no sample, and a series with no sample is left out" do
      Store.put_plug(fn conn ->
        Test.json(conn, %{
          status: "success",
          data: %{
            result: [
              %{
                metric: @host,
                values: [[300, "NaN"], [600.5, "13"], [900, "+Inf"], [1200, "1e+01"]]
              },
              %{metric: %{"host" => "none"}, values: [[300, "NaN"]]}
            ]
          }
        })
      end)

      assert MetricsStore.last_day("up") ==
               {:ok, [%{labels: @host, samples: [{600, 13.0}, {1200, 10.0}]}]}
    end

    test "Exceptions: an HTTP error, another shape and no answer each give an error" do
      Store.down()
      assert {:error, "the metrics store answered HTTP 503" <> _} = MetricsStore.last_day("up")

      Store.put_plug(&Test.json(&1, %{status: "error"}))
      assert {:error, "the metrics store answered HTTP 200" <> _} = MetricsStore.last_day("up")

      Store.put_plug(&Test.transport_error(&1, :econnrefused))
      assert {:error, "the metrics store did not answer" <> _} = MetricsStore.last_day("up")
    end
  end
end
