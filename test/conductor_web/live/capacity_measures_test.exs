defmodule ConductorWeb.CapacityMeasuresTest do
  @moduledoc "The words, the colors and the info pop-ups of the section Capacity (conductor#732)."

  use ExUnit.Case, async: true

  import Phoenix.LiveViewTest, only: [render_component: 2]

  alias ConductorWeb.CapacityMeasures
  alias ConductorWeb.ProgressMeasures
  alias ConductorWeb.ScreenComponents

  @names ~w(ci_places ci_wait cpu_busy memory_workstation memory_server disk_server)

  defp capacity(value, state) do
    charts =
      for name <- @names,
          do: %{
            name: name,
            values: [nil, value],
            states: [nil, state],
            budget: if(name != "ci_places", do: 85),
            warn_from: if(name != "ci_places", do: 68.0),
            places: 4,
            loading?: false
          }

    %{hours: [11, 12], charts: charts}
  end

  defp tile(capacity, name),
    do: capacity |> CapacityMeasures.of(10) |> Enum.find(&(&1.id == "measure-" <> name))

  defp draw(tile),
    do:
      render_component(&ScreenComponents.measure/1, Map.put_new(tile, :labels, []))
      |> LazyHTML.from_fragment()

  test "Zero: before the first read, the six tiles load, in the order of the page" do
    tiles = CapacityMeasures.of(nil, 10)
    assert Enum.map(tiles, & &1.id) == Enum.map(@names, &("measure-" <> &1))
    assert Enum.map(tiles, & &1.tile) == Enum.to_list(10..15)
    assert Enum.all?(tiles, &(&1.loading and &1.detail == ""))
    for tile <- tiles, do: assert(tile |> draw() |> LazyHTML.text() =~ "reading the last 24")
  end

  test "Zero: a chart with no value in the newest hour is not measured" do
    tile = tile(capacity(nil, nil), "cpu_busy")
    assert %{measured: false, state: :idle, detail: "no value in the last hour"} = tile
    assert tile |> draw() |> LazyHTML.text() =~ "not measured"
  end

  test "each tile names its value, its budget and its hours" do
    capacity = capacity(66.96, :ok)
    assert %{value: "67", unit: "%"} = tile(capacity, "disk_server")

    tray = ProgressMeasures.of(%{period: nil, hours: []}, capacity)
    assert Enum.map(tray, & &1.tile) == Enum.to_list(1..15)
    assert %{id: "measure-disk_server", labels: [nil, "12 PM"]} = List.last(tray)

    assert for(name <- @names, do: tile(capacity(3.94, :ok), name).detail) == [
             "3.9 of 4 in the last hour · no goal",
             "3.9 min p90 in the last hour · goal under 85 min",
             "3.9% average of the last hour · budget 85%",
             "3.9% average of the last hour · budget 85%",
             "3.9% average of the last hour · budget 85%",
             "3.9% now · budget 85%"
           ]
  end

  test "the color of a tile is the state of its signal" do
    for {state, color} <- [ok: :success, warn: :warning, over: :error],
        do: assert(tile(capacity(70, state), "memory_server").state == color)
  end

  test "the bar of the info pop-up is green to the warning, amber to the budget, and red past it" do
    doc = capacity(70, :warn) |> tile("memory_server") |> draw()
    bar = LazyHTML.query(doc, "[data-segment]")
    assert LazyHTML.attribute(bar, "data-segment") == ~w(success warning error)
    assert LazyHTML.attribute(bar, "x") == ~w(0% 68% 85%)
    assert doc |> LazyHTML.query("[data-info-goal]") |> LazyHTML.text() =~ ~r/budget\s+85%/
  end

  test "the CI places have no goal: no bar of states and no cause of red" do
    doc = capacity(4.0, :ok) |> tile("ci_places") |> draw()

    assert doc
           |> LazyHTML.query("[data-segment], [data-info-goal], [data-info-red]")
           |> Enum.empty?()

    assert doc |> LazyHTML.query("[data-info-now]") |> LazyHTML.text() =~ "4 of 4"
  end
end
