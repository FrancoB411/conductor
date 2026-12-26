defmodule Conductor.Core.CapacityChartsTest do
  # conductor#732: the six charts of the section Capacity.
  use ExUnit.Case, async: true

  alias Conductor.Core.Capacity
  alias Conductor.Core.CapacityCharts

  # Fri 2026-12-25, 2:30 PM EST.
  @now ~U[2026-12-25 19:30:00Z]
  @unix DateTime.to_unix(@now)

  defp charts(series, ci \\ []) do
    %{charts: charts} = CapacityCharts.of(%{now: @now, ci: ci, series: series}, "ws")
    Map.new(charts, &{&1.name, &1})
  end

  # A series of `host` with `{minutes before now, value}` samples, in the order of the store.
  defp series(host, samples),
    do: %{
      labels: %{"host" => host},
      samples: for({back, value} <- samples, do: {@unix - back * 60, value})
    }

  defp newest(chart), do: List.last(chart.values)

  # The enforced rule of the Card.
  describe "Each chart of the section Capacity reads its budget from the one list of budgets" do
    test "each chart has the budget of its kind, and passes it at that value" do
      budgets = Application.fetch_env!(:conductor, Capacity)[:budgets]

      kinds = %{
        "ci_wait" => :ci_queue,
        "cpu_busy" => :cpu,
        "memory_workstation" => :memory,
        "memory_server" => :memory,
        "disk_server" => :disk
      }

      for {name, kind} <- kinds, budget = Map.fetch!(budgets, kind) do
        for {value, state} <- [{budget * 0.79, :ok}, {budget * 1.0, :warn}, {budget + 0.1, :over}] do
          both = [series("ws", [{5, value}]), series("server", [{5, value}])]
          ci = List.duplicate(%{in_use: 1.0, wait: value}, 24)
          chart = charts(%{cpu: both, memory: both, disk: both}, ci)[name]

          assert %{budget: ^budget, warn_from: warn_from} = chart
          assert warn_from == Capacity.warns_at(kind)
          assert List.last(chart.states) == state, "#{name} at #{value}"
        end
      end
    end

    test "only the CI places in use have no budget" do
      assert for({name, %{budget: nil}} <- charts(%{}), do: name) == ["ci_places"]
      assert %{places: 4} = charts(%{})["ci_places"]
    end
  end

  test "Zero: no sample and no hour of CI give 24 hours with no value" do
    for {_name, chart} <- charts(%{}) do
      assert chart.values == List.duplicate(nil, 24)
      assert chart.states == List.duplicate(nil, 24)
      refute chart.loading?
    end
  end

  test "Zero: before the first read of CI, only its two charts load" do
    charts = charts(%{}, nil)
    assert for({name, %{loading?: true}} <- charts, do: name) == ["ci_places", "ci_wait"]
  end

  test "One: an hour is the 60 minutes up to the read, and an hour with no sample has no value" do
    chart = charts(%{cpu: [series("ws", [{90, 30.0}, {59, 10.0}, {0, 20.0}])]})["cpu_busy"]
    assert chart.values == List.duplicate(nil, 22) ++ [30.0, 15.0]
  end

  test "Boundaries: a sample of 24 hours ago is outside, and one after the last Clock Fact is in the newest hour" do
    samples = [{24 * 60, 99.0}, {24 * 60 - 1, 10.0}, {30, 20.0}, {-1, 40.0}]
    chart = charts(%{cpu: [series("ws", samples)]})["cpu_busy"]
    assert [10.0 | rest] = chart.values
    assert Enum.reject(rest, &is_nil/1) == [30.0]
  end

  test "Many: a machine with two disks shows the fullest, at the newest value of the hour" do
    disks = [
      series("server", [{50, 90.0}, {5, 40.0}]),
      series("server", [{50, 10.0}, {5, 60.0}]),
      series("ws", [{5, 99.0}])
    ]

    assert newest(charts(%{disk: disks})["disk_server"]) == 60.0
  end

  test "Many: the workstation and the server each show their own memory" do
    memory = [series("ws", [{5, 20.0}]), series("server", [{5, 70.0}])]
    charts = charts(%{memory: memory})
    assert newest(charts["memory_workstation"]) == 20.0
    assert newest(charts["memory_server"]) == 70.0
  end

  test "the hours are those of the Owner's clock, up to the hour of the read" do
    %{hours: hours} = CapacityCharts.of(%{now: @now, ci: [], series: %{}}, "ws")
    assert hours == Enum.to_list(15..23) ++ Enum.to_list(0..14)
  end
end
