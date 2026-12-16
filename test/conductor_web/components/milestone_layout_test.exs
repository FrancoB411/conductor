defmodule ConductorWeb.MilestoneLayoutTest do
  # The layout of the graph of a milestone drawer (conductor#485, `ConductorWeb.MilestoneLayout`). It keeps two rules of
  # the Card, for each graph below and for the drawing that the page shows at each width, 1 to 4 Cards in a row
  # (`MilestoneLayout.layouts/3`):
  #
  # - the graph draws only horizontal and vertical lines, no line passes behind a Card, and no two lines cross;
  # - each waiting Card gets one arrowhead, and the milestone node gets exactly one arrowhead from one trunk.
  #
  # The graphs are the real open milestones of 2026-12-16 (lib/conductor_web/storybook/milestones.json, the samples of the stories) and the shapes that
  # break a layout: a chain, a diamond, a hotspot, a wide layer, lines that skip rows, a cycle. The checks read the
  # points of the drawn lines with their own code, not with the layout's search.
  use ExUnit.Case, async: true

  alias ConductorWeb.MilestoneLayout

  @fixture "lib/conductor_web/storybook/milestones.json"

  # Each shape as {name, [{waited_on, waiter}]}; a Card that no Card waits on ends its chain in the milestone.
  @shapes [
    {"one Card", [], ["A"]},
    {"chain", [{"A", "B"}, {"B", "C"}, {"C", "D"}], []},
    {"diamond", [{"A", "B"}, {"A", "C"}, {"B", "D"}, {"C", "D"}], []},
    {"hotspot", for(w <- ~w(B C D E F), do: {"A", w}) ++ [{"G", "H"}, {"H", "C"}], ["I", "J"]},
    {"wide", for(n <- 1..9, do: {"root", "L#{n}"}), []},
    {"many loose Cards", [], for(n <- 1..10, do: "L#{n}")},
    {"lines that skip rows", [{"A", "B"}, {"B", "C"}, {"C", "D"}, {"A", "D"}, {"A", "C"}], ["E"]},
    {"more lines that skip rows than a phone has lanes",
     [{"A", "B"}, {"B", "C"}, {"C", "D"}, {"D", "E"}, {"E", "F"}, {"F", "G"}] ++
       for(card <- ~w(A B C D E), do: {card, "G"}), []},
    # Four lines of no shared Card skip the same rows, one inside the other: a phone's margins hold three free lanes.
    {"nested lines that skip rows",
     for(n <- 1..9, do: {"N#{n}", "N#{n + 1}"}) ++ for(i <- 1..4, do: {"N#{i}", "N#{11 - i}"}),
     []},
    {"two repos", [{"Dendral-Platform#802", "conductor#7"}, {"conductor#7", "conductor#9"}],
     ["conductor#8"]},
    {"a cycle", [{"A", "B"}, {"B", "A"}, {"B", "C"}], ["D"]}
  ]

  test "the real milestones and each shape draw square lines that cross no line and pass behind no Card" do
    for {name, order, edges} <- graphs(), {columns, layout} <- drawings(order, edges) do
      where = "#{name}, #{columns} in a row"

      for card <- order,
          do: assert(Map.has_key?(layout.boxes, card), "#{where}: #{card} has its box")

      for line <- layout.lines, segment <- segments(line) do
        assert square?(segment), "#{where}: #{inspect(line.points)} is horizontal or vertical"

        for {card, box} <- layout.boxes,
            do: refute(inside?(segment, box), "#{where}: a line passes behind #{card}")
      end

      crossings =
        for [a, b] <- pairs(layout.lines),
            a.from != b.from and a.to != b.to,
            sa <- segments(a),
            sb <- segments(b),
            touch?(sa, sb),
            do: {a.from, a.to, b.from, b.to}

      assert crossings == [], "#{where}: no two lines cross"
    end
  end

  # Success Criteria: two lines of different edges never run on the same x (or the same y) within 12 px of each other,
  # side by side or end to end, so two lines never read as one link.
  test "two lines of different edges keep 12 px apart" do
    for {name, order, edges} <- graphs(), {columns, layout} <- drawings(order, edges) do
      close =
        for [a, b] <- pairs(layout.lines),
            a.from != b.from and a.to != b.to,
            sa <- segments(a),
            sb <- segments(b),
            close?(sa, sb),
            do: {a.from, a.to, b.from, b.to}

      assert close == [],
             "#{name}, #{columns} in a row: lines of different edges keep 12 px apart"
    end
  end

  test "each waiting Card gets one arrowhead, and the milestone node one, at the end of one trunk" do
    for {name, order, edges} <- graphs(),
        order != [],
        {columns, layout} <- drawings(order, edges) do
      where = "#{name}, #{columns} in a row"
      targets = layout.lines |> Enum.map(& &1.to) |> Enum.uniq() |> Enum.sort_by(&inspect/1)
      heads = Enum.map(layout.heads, & &1.to)

      assert Enum.sort_by(heads, &inspect/1) == targets,
             "#{where}: one arrowhead for each Card a line enters, and one for the milestone"

      assert :milestone in heads

      # Every line into one node ends at that node's one arrowhead, at the top edge of the node.
      for head <- layout.heads do
        ends =
          for line <- layout.lines, line.to == head.to, uniq: true, do: List.last(line.points)

        assert ends == [{head.x, head.y}],
               "#{where}: every line into #{inspect(head.to)} ends at its one arrowhead"
      end

      # One trunk: the last segment of each line into the milestone is the same vertical, down to the node's top edge.
      [head] = for head <- layout.heads, head.to == :milestone, do: head
      assert head.y == layout.milestone.y
      assert layout.milestone.x == 0 and layout.milestone.w == layout.width

      for line <- layout.lines, line.to == :milestone do
        [{x1, _y1}, {x2, _y2}] = Enum.take(line.points, -2)

        assert x1 == head.x and x2 == head.x,
               "#{where}: the line from #{line.from} joins the trunk"
      end
    end
  end

  test "a Card stands under each Card it waits on, and the milestone node under every Card" do
    for {name, order, edges} <- graphs(), {columns, layout} <- drawings(order, edges) do
      for {from, to} <- edges, to != :milestone, not cycle?(name) do
        assert bottom(layout.boxes[from]) < layout.boxes[to].y,
               "#{name}: #{to} stands under #{from}"
      end

      for {_card, box} <- layout.boxes, do: assert(bottom(box) < layout.milestone.y)
      assert layout.height == bottom(layout.milestone)
    end
  end

  test "a row holds as many Cards as the width gives, and a phone draws one full-width Card in each row" do
    edges = for n <- 1..9, do: {"root", "L#{n}"}
    order = ["root" | for(n <- 1..9, do: "L#{n}")]

    for columns <- 1..4 do
      layout = drawing(order, edges, columns)
      rows = layout.boxes |> Map.delete("root") |> Map.values() |> Enum.group_by(& &1.y)
      assert rows |> Map.values() |> Enum.map(&length/1) |> Enum.max() == columns

      assert map_size(rows) == ceil(9 / columns),
             "the 9 Cards of one layer fill #{ceil(9 / columns)} rows"

      for {_card, box} <- layout.boxes, do: assert(box.x >= 0 and box.x + box.w <= layout.width)
    end

    phone = drawing(order, edges, 1)
    widths = phone.boxes |> Map.values() |> Enum.map(& &1.w) |> Enum.uniq()
    assert widths == [phone.width - 2 * hd(Map.values(phone.boxes)).x]
  end

  test "the widths of the drawing are the container sizes of the theme" do
    css = File.read!("assets/css/app.css")

    for columns <- 2..4 do
      width = drawing([], [], columns).width

      [rem] =
        Regex.run(~r/--container-graph-#{columns}:\s*([\d.]+)rem;/, css, capture: :all_but_first)

      {value, ""} = Float.parse(rem)
      assert value * 16 == width, "--container-graph-#{columns} is #{width} px"
    end
  end

  test "a phone that runs out of lanes widens its margins, and its Cards still take one full-width row" do
    nodes = for n <- 1..10, do: "N#{n}"
    edges = chain(nodes) ++ nested(10, 4) ++ [{"N10", :milestone}]
    phone = drawing(nodes, edges, 1)
    plain = drawing(~w(A B), [{"A", "B"}, {"B", :milestone}], 1)

    assert phone.width == plain.width
    assert hd(Map.values(phone.boxes)).x > hd(Map.values(plain.boxes)).x
    assert phone.boxes |> Map.values() |> Enum.map(&{&1.x, &1.w}) |> Enum.uniq() |> length() == 1
  end

  # Five lines of no shared Card skip the same rows, one inside the other: the gutters of 2 and 3 Cards in a row hold
  # too few lanes, so those widths show the phone drawing, which adds lanes, and no line crosses at any width.
  test "a width whose own drawing still crosses shows a narrower drawing that does not" do
    nodes = for n <- 1..12, do: "N#{n}"
    edges = chain(nodes) ++ nested(12, 5) ++ [{"N12", :milestone}]
    shown = MilestoneLayout.layouts(nodes, edges, &height/1)

    assert Enum.map(shown, fn {slot, _layout} -> slot end) == [1, 2, 3, 4]
    assert Enum.all?(shown, fn {_slot, layout} -> layout.faults == 0 end)
    assert Enum.any?(shown, fn {slot, layout} -> slot > 1 and layout.columns == 1 end)
  end

  test "a slanted segment counts as a fault of a drawing" do
    alias ConductorWeb.MilestoneLayout.Lines

    assert Lines.faults([%{from: "A", to: "B", points: [{0, 0}, {10, 10}]}]) == 1
    assert Lines.faults([%{from: "A", to: "B", points: [{0, 0}, {0, 10}, {10, 10}]}]) == 0
  end

  test "a path keeps the fraction of a point and drops the fraction of a whole one" do
    alias ConductorWeb.MilestoneLayout.Lines

    assert Lines.rounded([{0.5, 0}, {0.5, 10.25}, {4.0, 10.25}]) ==
             "M0.5,0 L0.5,8.5 Q0.5,10.25 2.25,10.25 L4,10.25"
  end

  test "a milestone with no Card draws only the milestone node" do
    for columns <- 1..4 do
      layout = drawing([], [], columns)
      assert layout.boxes == %{}
      assert layout.lines == [] and layout.heads == []
      assert layout.height == bottom(layout.milestone)
    end
  end

  test "the same Cards and edges give the same drawing" do
    for {_name, order, edges} <- graphs() do
      assert drawing(order, edges, 3) ==
               drawing(order, edges, 3)
    end
  end

  # Each graph: its name, its Cards in order and its edges, with an edge to the milestone from each Card of the
  # milestone that no Card of it waits on.
  defp graphs do
    real =
      for milestone <- @fixture |> File.read!() |> Jason.decode!() |> Map.fetch!("milestones"),
          do: real(milestone)

    real ++ for({name, card_edges, loose} <- @shapes, do: shape(name, card_edges, loose))
  end

  defp real(milestone) do
    held = milestone["held"]
    own = held |> Map.keys() |> Enum.sort()
    card_edges = for {card, %{"blockers" => on}} <- held, blocker <- on, do: {blocker, card}

    {milestone["title"], Enum.sort(Map.keys(milestone["other_blockers"])) ++ own,
     card_edges ++ ends(own, card_edges)}
  end

  defp shape(name, card_edges, loose) do
    cards = Enum.uniq(Enum.flat_map(card_edges, &Tuple.to_list/1) ++ loose)
    {name, cards, card_edges ++ ends(cards, card_edges)}
  end

  # An edge to the milestone from each Card of `own` that no Card waits on.
  defp ends(own, card_edges) do
    waited = MapSet.new(for {on, _card} <- card_edges, do: on)
    for card <- own, not MapSet.member?(waited, card), do: {card, :milestone}
  end

  # The drawing that the page shows at `columns` Cards in a row (`MilestoneLayout.layouts/3`).
  defp drawing(order, edges, columns) do
    {^columns, layout} = order |> drawings(edges) |> List.keyfind(columns, 0)
    layout
  end

  defp drawings(order, edges), do: MilestoneLayout.layouts(order, edges, &height/1)

  defp chain(cards), do: for([a, b] <- Enum.chunk_every(cards, 2, 1, :discard), do: {a, b})

  # `k` lines that skip rows, one inside the other: from N1 to N`n`, from N2 to N`n-1`, and so on.
  defp nested(n, k), do: for(i <- 1..k, do: {"N#{i}", "N#{n + 1 - i}"})

  defp cycle?(name), do: name == "a cycle"

  # A Card with a reason line is taller, as on the page.
  defp height(card), do: if(rem(:erlang.phash2(card), 3) == 0, do: 102, else: 80)

  defp segments(line),
    do: for([a, b] <- Enum.chunk_every(line.points, 2, 1, :discard), do: {a, b})

  defp pairs(lines),
    do: for({a, i} <- Enum.with_index(lines), b <- Enum.drop(lines, i + 1), do: [a, b])

  defp square?({{x1, y1}, {x2, y2}}), do: x1 == x2 or y1 == y2

  # A segment enters the inside of a box, not only its edge.
  defp inside?({{x1, y1}, {x2, y2}}, box) do
    max(x1, x2) > box.x and min(x1, x2) < box.x + box.w and max(y1, y2) > box.y and
      min(y1, y2) < box.y + box.h
  end

  # Two segments meet or overlap anywhere, their ends too.
  defp touch?({{ax1, ay1}, {ax2, ay2}}, {{bx1, by1}, {bx2, by2}}) do
    overlap?(ax1, ax2, bx1, bx2) and overlap?(ay1, ay2, by1, by2)
  end

  # Two parallel segments closer than 12 px: their lines are less than 12 px apart, and so are their ends.
  defp close?({{ax, ay1}, {ax, ay2}}, {{bx, by1}, {bx, by2}}),
    do: near?(ax, bx, {ay1, ay2, by1, by2})

  defp close?({{ax1, ay}, {ax2, ay}}, {{bx1, by}, {bx2, by}}),
    do: near?(ay, by, {ax1, ax2, bx1, bx2})

  defp close?(_a, _b), do: false

  defp near?(a, b, {a1, a2, b1, b2}), do: abs(a - b) < 12 and gap(a1, a2, b1, b2) < 12

  defp gap(a1, a2, b1, b2), do: max(min(a1, a2), min(b1, b2)) - min(max(a1, a2), max(b1, b2))

  defp overlap?(a1, a2, b1, b2),
    do: max(min(a1, a2), min(b1, b2)) <= min(max(a1, a2), max(b1, b2))

  defp bottom(box), do: box.y + box.h
end
