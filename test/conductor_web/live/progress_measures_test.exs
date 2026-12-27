defmodule ConductorWeb.ProgressMeasuresTest do
  @moduledoc """
  Keeps the rule of conductor#645: "Each measure of the tray has its info text". Each measure that
  `ConductorWeb.ProgressMeasures` gives has the words of its info pop-up: what it counts, two or three usual causes of
  red, a chart of the page to read next, and a scale that holds its goal, its far line and its normal band. Its tile
  then draws the info icon, and the pop-up holds the four parts of the approved design in their order.

  Keeps the rule of conductor#685: "A value that no Sensor read since the start is unknown, not empty". A window with
  no hour, which no read of the Measures Sensor since the start covers, gives each measure as loading, never "not
  measured" or "not counted yet", and the count of the Cards merged today as `:loading`, never 0. "not measured" is
  only for a measure that a read window holds no value of.
  """

  use ExUnit.Case, async: true

  import Phoenix.LiveViewTest, only: [render_component: 2]

  alias ConductorWeb.ProgressMeasures
  alias ConductorWeb.ScreenComponents

  @midnight ~U[2026-12-07 05:00:00Z]

  @targets [
    {"cards_merged", "Speed", 2, 1.0},
    {"queue_wait", "Speed", 3600, 1.5 * 3600},
    {"build_to_merge", "Speed", 9000, 4.8 * 3600},
    {"ci_rounds", "Speed", 3, 5.1},
    {"ci_round_minutes", "Speed", 7, 20.0},
    {"page_load", "Speed", 2, 0.1},
    {"delays", "Reliability", 0, 1},
    {"change_failure_rate", "Reliability", 0.15, 0.0},
    {"owner_messages_per_card", "Reliability", 1, 2.7},
    {"rule_breaks_per_100", "Reliability", 2, 8.5}
  ]

  # Two hours of today, each with the value of each measure.
  defp today do
    measures =
      for {name, goal, target, value} <- @targets,
          do: %{name: name, goal: goal, target: target, value: value}

    %{
      period: "last-24-hours",
      hours:
        for(h <- 0..1, do: %{at: DateTime.add(@midnight, h * 3600), hour: h, measures: measures})
    }
  end

  # The tiles of Speed and Reliability: the section Capacity has its own test (conductor#732).
  defp ten(today), do: today |> ProgressMeasures.of(nil) |> Enum.take(10)

  test "each measure of the tray has its info text" do
    measures = ten(today())
    ids = MapSet.new(measures, &("#" <> &1.id))
    assert length(measures) == length(@targets)

    for %{label: label, info: info, band: {low, high}} <- measures do
      assert info.counts =~ ~r/^\S.+\.$/, "#{label}: one sentence says what it counts"
      assert length(info.red) in 2..3, "#{label}: two or three causes of red"
      for cause <- info.red, do: assert(cause =~ ~r/^\S.+\.$/, "#{label}: #{inspect(cause)}")

      # The chart to read next is another chart of the tray, or the Owner's to-do list.
      {next, href} = info.next
      assert href in ids or href == "#owner-to-do", "#{label}: #{href} is on the page"
      assert next != label

      {scale, _scale_label} = info.scale
      {goal, _goal_label} = info.goal
      assert scale > goal, "#{label}: the scale holds the goal"
      assert scale >= high and low >= 0, "#{label}: the scale holds the normal band"
      assert info.far == nil or info.far < scale, "#{label}: the scale holds the far line"
      assert info.caveat == nil or info.caveat =~ ~r/^\S.+\.$/
    end
  end

  test "each tile has its info icon, and its pop-up holds the four parts of the design in order" do
    for measure <- ten(today()) do
      doc = render_component(&ScreenComponents.measure/1, measure) |> LazyHTML.from_fragment()
      pop = LazyHTML.query(doc, "##{measure.id}-info")

      assert LazyHTML.attribute(pop, "popover") == ["auto"]

      assert doc |> LazyHTML.query("[data-info-icon]") |> LazyHTML.attribute("popovertarget") ==
               [measure.id <> "-info"]

      parts =
        for part <-
              LazyHTML.query(
                pop,
                "[data-info-counts], [data-info-bar], [data-info-red], [data-info-next]"
              ) do
          cond do
            LazyHTML.attribute(part, "data-info-counts") != [] -> :counts
            LazyHTML.attribute(part, "data-info-bar") != [] -> :where_it_stands
            LazyHTML.attribute(part, "data-info-red") != [] -> :red
            true -> :next
          end
        end

      assert Enum.dedup(parts) == [:counts, :where_it_stands, :red, :next], measure.label
    end
  end

  test "a window that no Sensor read since the start is unknown: each measure loads, and the merged count is no 0" do
    unread = %{period: "last-24-hours", hours: []}

    for measure <- ten(unread) do
      assert %{loading: true, detail: "", value: nil} = measure

      doc = render_component(&ScreenComponents.measure/1, measure) |> LazyHTML.from_fragment()
      value = LazyHTML.query(doc, "##{measure.id}-value")

      assert LazyHTML.attribute(value, "data-loading") == [""], measure.label
      assert LazyHTML.text(value) =~ "reading the last 24 hours"
      assert LazyHTML.query(value, "[data-pulse]") |> Enum.count() == 1
      refute LazyHTML.text(doc) =~ "not counted yet"
      assert LazyHTML.query(doc, "##{measure.id}-note") |> Enum.count() == 0
    end

    assert ProgressMeasures.merged_today(unread) == :loading
  end

  test "a read window with no value of a measure shows that measure as not measured, not as loading" do
    %{hours: [first, second]} = read = today()
    hours = for hour <- [first, second], do: %{hour | measures: tl(hour.measures)}
    [no_value | measured] = ten(%{read | hours: hours})

    assert %{id: "measure-cards_merged", loading: false, measured: false} = no_value
    doc = render_component(&ScreenComponents.measure/1, no_value) |> LazyHTML.from_fragment()
    assert LazyHTML.text(LazyHTML.query(doc, "#measure-cards_merged-value")) =~ "not measured"
    assert LazyHTML.query(doc, "[data-loading]") |> Enum.count() == 0

    for measure <- measured, do: assert(%{loading: false, measured: true} = measure)
    assert ProgressMeasures.merged_today(%{read | hours: hours}) == 0
  end

  test "a measure with no hour of today still has its info, with no value of now" do
    for %{info: info} <- ten(%{period: nil, hours: []}) do
      assert info.now == nil
      assert info.goal == nil
      assert info.counts != ""
    end
  end
end
