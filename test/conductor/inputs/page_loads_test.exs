defmodule Conductor.Inputs.PageLoadsTest do
  # conductor#611: the store of today's page loads keeps each load in its hour, at most 500 for each hour, and drops
  # each hour of an earlier day. The app attaches its handler to the end of each page load.
  # Not async: the store is one named process, and the test starts it again with no load.
  use ExUnit.Case, async: false

  alias Conductor.Inputs.PageLoads
  alias Conductor.Inputs.Sensors.Clock

  # Thu 2026-12-17, the Owner's midnight.
  @from ~U[2026-12-17 05:00:00Z]

  setup do
    :ok = Supervisor.terminate_child(Conductor.Supervisor, PageLoads)
    {:ok, _pid} = Supervisor.restart_child(Conductor.Supervisor, PageLoads)
    :ok
  end

  defp at(hour, minute), do: DateTime.add(@from, hour * 3600 + minute * 60)

  # The end of a page load that took `seconds`, at `at` by a Clock that the test sets.
  defp record(at, seconds) do
    duration = System.convert_time_unit(round(seconds * 1_000_000), :microsecond, :native)

    PageLoads.handle_event([:conductor, :page, :load, :stop], %{duration: duration}, %{}, fn ->
      DateTime.to_unix(at)
    end)
  end

  defp day, do: PageLoads.between(@from, at(24, 0))

  test "the store keeps each load in its hour, and gives the loads of a period, the oldest hour first" do
    record(at(10, 30), 2.0)
    record(at(9, 10), 1.0)
    record(at(9, 50), 1.5)

    assert day() == {:ok, [{at(9, 0), 1.0}, {at(9, 0), 1.5}, {at(10, 0), 2.0}]}
    assert PageLoads.between(at(10, 0), at(10, 30)) == {:ok, [{at(10, 0), 2.0}]}
  end

  test "the store keeps at most 500 loads for each hour, the newest ones" do
    for k <- 1..520, do: record(at(9, 0), k)

    {:ok, loads} = day()
    assert length(loads) == 500
    assert Enum.map(loads, &elem(&1, 1)) == Enum.to_list(21..520)
  end

  test "the first load of a new day of the Owner drops each hour of the day before" do
    record(at(23, 30), 1.0)
    # 00:10 AM of the next day, in the Owner's time zone.
    record(at(24, 10), 0.5)

    assert day() == {:ok, []}
    assert PageLoads.between(at(24, 0), at(48, 0)) == {:ok, [{at(24, 0), 0.5}]}
  end

  test "the app attaches the handler, and the end of a page load records its seconds at the hour of the Clock" do
    assert Enum.any?(
             :telemetry.list_handlers([:conductor, :page, :load, :stop]),
             &(&1.id == PageLoads)
           )

    duration = System.convert_time_unit(1_250, :millisecond, :native)

    :telemetry.execute([:conductor, :page, :load, :stop], %{duration: duration}, %{
      page: "progress"
    })

    now = DateTime.from_unix!(Clock.now())
    {:ok, loads} = PageLoads.between(DateTime.add(now, -3600), DateTime.add(now, 3600))
    assert [{_hour, 1.25}] = loads
  end

  test "a second attach changes nothing: the app keeps one handler" do
    assert PageLoads.attach() == :ok

    assert [_one] =
             :telemetry.list_handlers([:conductor, :page, :load, :stop])
             |> Enum.filter(&(&1.id == PageLoads))
  end

  test "the store gives an error, not a crash, when its process does not answer" do
    on_exit(fn -> Supervisor.restart_child(Conductor.Supervisor, PageLoads) end)
    :ok = Supervisor.terminate_child(Conductor.Supervisor, PageLoads)

    assert {:error, {:exit, _reason}} = day()
  end
end
