defmodule ConductorWeb.MilestoneLayoutTest do
  # The layout of the milestone graph (conductor#476, `ConductorWeb.MilestoneLayout`): a Card stands after each Card it
  # waits on, the milestone node stands after every Card, in both directions, and a cycle of dependencies ends.
  use ExUnit.Case, async: true

  alias ConductorWeb.MilestoneLayout

  # A waits on nothing; C waits on B; D waits on C and on A. A and D end their chains in the milestone.
  @order ["A", "B", "C", "D"]
  @edges [{"B", "C"}, {"C", "D"}, {"A", "D"}, {"D", :milestone}]

  test "across: each Card stands right of each Card it waits on, and the milestone node right of every Card" do
    layout = MilestoneLayout.layout(@order, @edges, :across)

    for {from, to} <- @edges, do: assert(right(layout.boxes[from]) < layout.boxes[to].x)
    for card <- @order, do: assert(right(layout.boxes[card]) < layout.boxes.milestone.x)
    assert right(layout.boxes.milestone) < layout.width
    assert length(layout.paths) == length(@edges)
  end

  test "down: each Card stands under each Card it waits on, two in a row, and the milestone node under every Card" do
    layout = MilestoneLayout.layout(@order, @edges, :down)

    for {from, to} <- @edges, do: assert(bottom(layout.boxes[from]) < layout.boxes[to].y)
    for card <- @order, do: assert(bottom(layout.boxes[card]) < layout.boxes.milestone.y)

    # A and B wait on nothing: one row of the first band. The width holds two Cards, not the whole graph.
    assert layout.boxes["A"].y == layout.boxes["B"].y
    assert layout.width < 360
  end

  test "a wide tray draws across, and in rows of six once a level holds more than 8 Cards" do
    assert MilestoneLayout.wide(@order, @edges) == :across

    many = for n <- 1..9, do: "L#{n}"
    edges = for card <- many, do: {card, :milestone}
    assert MilestoneLayout.wide(many, edges) == :rows

    layout = MilestoneLayout.layout(many, edges, :rows)
    assert layout.boxes["L1"].y == layout.boxes["L6"].y
    assert layout.boxes["L7"].y > layout.boxes["L6"].y
    for card <- many, do: assert(layout.boxes[card].y < layout.boxes.milestone.y)
  end

  test "a milestone with no Card draws only the milestone node, across and down" do
    assert MilestoneLayout.wide([], []) == :across

    for direction <- [:across, :rows, :down] do
      layout = MilestoneLayout.layout([], [], direction)
      assert Map.keys(layout.boxes) == [:milestone]
      assert layout.paths == []
      assert layout.height > layout.boxes.milestone.h
    end
  end

  test "a cycle of dependencies ends, and each Card of it still has its box" do
    layout = MilestoneLayout.layout(["A", "B"], [{"A", "B"}, {"B", "A"}], :across)
    assert MapSet.new(Map.keys(layout.boxes)) == MapSet.new(["A", "B", :milestone])
  end

  defp right(box), do: box.x + box.w
  defp bottom(box), do: box.y + box.h
end
