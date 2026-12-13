defmodule ConductorWeb.LaneLayoutTest do
  # The layout of the arrows of the dependency tray is a pure function of the Cards and their edges (conductor#453).
  use ExUnit.Case, async: true

  alias ConductorWeb.LaneLayout

  test "the Cards that the picked Card waits on stand left, and the Cards that wait on it right, in edge order" do
    edges = [{"a", "p"}, {"p", "x"}, {"b", "p"}, {"p", "y"}, {"c", "d"}]
    layout = LaneLayout.tray("p", edges)

    assert Enum.map(layout.waits_on, &elem(&1, 0)) == ["a", "b"]
    assert Enum.map(layout.waited_by, &elem(&1, 0)) == ["x", "y"]
    refute layout.compact_in
    refute layout.compact_out
  end

  test "a Card alone on its side draws no vertical line: its arrow runs straight across" do
    layout = LaneLayout.tray("p", [{"a", "p"}, {"p", "x"}])
    assert layout.waits_on == [{"a", :only}]
    assert layout.waited_by == [{"x", :only}]
  end

  test "the Cards of a side draw one vertical line in the gap, from the middle of the first to the middle of the last" do
    layout = LaneLayout.tray("p", [{"a", "p"}, {"b", "p"}, {"p", "x"}, {"p", "y"}, {"p", "z"}])

    assert layout.waits_on == [{"a", :first}, {"b", :last}]
    assert layout.waited_by == [{"x", :first}, {"y", :middle}, {"z", :last}]
  end

  test "a side with more than 5 Cards is compact" do
    edges = for(n <- 1..4, do: {n, :p}) ++ for(n <- 1..16, do: {:p, {:w, n}})
    layout = LaneLayout.tray(:p, edges)

    assert length(layout.waits_on) == 4
    assert length(layout.waited_by) == 16
    assert Enum.count(layout.waited_by, &(elem(&1, 1) == :middle)) == 14
    refute layout.compact_in
    assert layout.compact_out
  end

  test "a Card with no edges has no arrows" do
    assert %{waits_on: [], waited_by: []} = LaneLayout.tray("p", [])
  end

  test "the same Cards and edges give the same layout" do
    edges = [{"a", "p"}, {"p", "x"}]
    assert LaneLayout.tray("p", edges) == LaneLayout.tray("p", edges)
  end
end
