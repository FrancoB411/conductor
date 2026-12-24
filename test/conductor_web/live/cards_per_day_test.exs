defmodule ConductorWeb.CardsPerDayTest do
  @moduledoc """
  The tile "Cards done per day" (conductor#733) in each of its data states: today unread, no saved day, one saved day,
  a day between two gaps, a day with no Card, and a full month.
  """

  use ExUnit.Case, async: true

  import Phoenix.LiveViewTest, only: [render_component: 2]

  alias ConductorWeb.CardsPerDay
  alias ConductorWeb.ScreenComponents

  @today ~D[2026-12-23]

  # The 29 full days before today, with `counts` for the newest ones and no saved measures for the others.
  defp days(counts) do
    counts = List.duplicate(nil, 29 - length(counts)) ++ counts
    for {n, i} <- Enum.with_index(counts), do: %{day: Date.add(@today, i - 29), cards: n}
  end

  defp draw(tile),
    do: render_component(&ScreenComponents.measure/1, tile) |> LazyHTML.from_fragment()

  defp count(doc, selector), do: doc |> LazyHTML.query(selector) |> Enum.count()

  test "zero: no saved day shows today only, with no line and no normal range" do
    for days <- [days([]), []] do
      tile = CardsPerDay.of(days, 4)
      assert %{value: "4", detail: "best day today: 4", band: nil, loading: false} = tile
      doc = draw(tile)
      assert count(doc, "[data-chart]") == 0
      assert count(doc, "[data-info-band], [data-info-band-line], [data-info-red]") == 0
      assert count(doc, "[data-info-now]") == 1
    end

    assert CardsPerDay.of(days([]), 0).detail == "no Card done yet"
  end

  test "today is unread until the first read since the start: the tile loads" do
    tile = CardsPerDay.of(days([3, 5]), :loading)
    assert %{loading: true, value: nil, detail: "", state: :idle} = tile
    assert count(draw(tile), "[data-chart-loading]") == 1
  end

  test "one: one saved day draws the dashed line to today only" do
    doc = CardsPerDay.of(days([18]), 6) |> draw()
    assert count(doc, "[data-run]") == 1
    assert count(doc, "[data-run][data-dashed]") == 1

    assert CardsPerDay.of(days([18]), 6).detail ==
             "18 a day in the last 7 days · best day Dec 22: 18"
  end

  test "a day between two gaps shows as a dot, and today after a gap has no line" do
    doc = CardsPerDay.of(days([8, 9, nil, 7, nil]), 6) |> draw()
    assert count(doc, "[data-lone]") == 1
    assert doc |> LazyHTML.query("[data-lone]") |> LazyHTML.attribute("data-state") == []
    assert count(doc, "[data-dashed]") == 0
    assert count(doc, "[data-end]") == 1
  end

  test "a mean leaves out a day with no saved measures, and shows one decimal" do
    assert CardsPerDay.of(days([1, 2, nil, 2]), 0).detail =~ "1.7 a day in the last 7 days"
  end

  test "the newest of two equal best days is the best day" do
    assert CardsPerDay.of(days([9, 2, 9, 1]), 3).detail =~ "best day Dec 21: 9"
  end

  test "many: a full month has its normal range, a scale that holds the best day, and no color of a missed goal" do
    tile = CardsPerDay.of(days(Enum.to_list(1..29)), 0)
    assert tile.band == {4, 26}
    assert %{band_label: "4 to 26", scale: {30, "30"}, goal: nil, red: []} = tile.info
    assert Enum.uniq(tile.states) == [:success]
    assert count(draw(tile), "[data-shade]") == 0
    # 6 saved days are too few for a range.
    assert CardsPerDay.of(days([1, 2, 3, 4, 5, 6]), 0).band == nil
    assert CardsPerDay.of(days([1, 2, 3, 4, 5, 6, 7]), 0).band == {2, 6}
  end
end
