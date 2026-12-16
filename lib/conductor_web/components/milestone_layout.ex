defmodule ConductorWeb.MilestoneLayout do
  @moduledoc """
  The layout of the dependency graph of one milestone drawer (conductor#485): where each Card and the milestone node
  stand, and the squared path of each line. It is a pure function of the Cards, the edges, the number of columns and
  the height of each Card, so the server draws the graph and the page needs no script to measure the Cards.

  An edge is `{waited_on, waiter}`, and `{card, :milestone}` ends a chain in the milestone node.

  - **Layers.** A Card stands one layer after the last Card it waits on (the longest path), and a Card that waits on
    none stands just above the first Card that waits on it; while lines still cross, the search tries each Card as low
    as it can stand. A Card with no edge to another Card stands in the last layer, next to the milestone. An edge that closes a cycle cannot point down: the
    layout leaves it out, and the Card it leaves becomes an end of a chain.
  - **Rows.** Each layer folds into rows of `columns` Cards. A Card stands near the middle column of the Cards it waits
    on (the barycenter), and the layout then swaps two places of a layer while the lines cross less.
  - **Lines.** A line runs only in the gap under a row, in a gutter between two columns, or in a margin: never behind a
    Card. It leaves a Card at the middle of its bottom edge and enters a Card at the middle of its top edge, and each
    of its segments is horizontal or vertical. The lines into one Card share one track of the gap, so they merge onto
    one line with one arrowhead. A line that skips rows runs down a lane of a gutter or a margin. Each end of a chain
    joins one trunk, which runs into the full-width milestone node at the bottom, with its one arrowhead.

  The page draws each width: one Card in each row on a phone, at the full width (`test/visual/designs/progress-lanes.css`,
  line 110), and 2, 3 or 4 Cards in each row on wider screens, each Card #{184} px wide. A container query picks the
  width that fits (the `width` of each layout, the `--container-graph-*` sizes of `assets/css/app.css`). On a phone the drawing is
  #{352} px wide, and the page stretches it to the width of the drawer.
  """

  alias ConductorWeb.MilestoneLayout.Lines
  alias ConductorWeb.MilestoneLayout.Routes

  @card_width 184
  # The gutter holds three lanes 12 px apart (`Lines.apart/0`); a phone's margin holds two, and more when the
  # lines need them (`draw/3`).
  @gutter 36
  @margin 14
  @phone_margin 26
  @phone_width 352
  @gap 16
  @end_height 36
  @passes 30
  # A phone drawing adds a lane to each margin while lines still cross, up to this many (`lanes/3`).
  @extra_lanes 4
  # The work of one layout: the search stops when it has drawn the paths of this many routes of 10 Cards (the cost of
  # `Routes.route/4`), so a milestone of many Cards takes about a fixed time, and keeps the best drawing it found.
  @budget 4000

  @typedoc "Where a node stands: its left and top edge, its width and its height, in px."
  @type box :: %{x: number(), y: number(), w: number(), h: number()}

  @typedoc "One line: the edge it draws, and its points from the Card waited on to the node that waits."
  @type line :: %{
          from: term(),
          to: term() | :milestone,
          points: [{number(), number()}],
          d: String.t()
        }

  @typedoc "The layout of a milestone graph at one number of columns, with its faults (`Lines.faults/1`)."
  @type t :: %{
          columns: pos_integer(),
          width: number(),
          height: number(),
          boxes: %{term() => box()},
          milestone: box(),
          lines: [line()],
          heads: [%{to: term() | :milestone, x: number(), y: number()}],
          faults: non_neg_integer()
        }

  defp total(1), do: @phone_width
  defp total(p), do: p * @card_width + (p - 1) * @gutter + 2 * @margin

  defp margin(1, extra), do: @phone_margin + Lines.apart() * extra
  defp margin(_columns, _extra), do: @margin

  @doc """
  The drawing of each width, `{columns, layout}` for 1 to 4 Cards in a row. A width whose own layout still has a fault
  takes the widest narrower layout of fewer faults: a phone layout adds lanes until its lines cross no line, and the
  page stretches it to any width.
  """
  @spec layouts([term()], [{term(), term()}], (term() -> number())) :: [{1..4, t()}]
  def layouts(order, edges, heights) do
    drawn = for columns <- 1..4, do: layout(order, edges, columns, heights)

    for slot <- 1..4,
        do: {slot, drawn |> Enum.take(slot) |> Enum.reverse() |> Enum.min_by(& &1.faults)}
  end

  # The layout of the Cards of `order` and of the milestone node, from `edges`, with `columns` Cards in each row and the
  # height of each Card from `heights`, a function of the Card.
  defp layout(order, edges, columns, heights) when columns in 1..4 do
    graph = graph(order, edges, heights)

    case graph.ids do
      [] -> empty(geometry(columns, 0))
      _cards -> draw(graph, columns, 0)
    end
  end

  # A phone drawing whose lines still cross draws again with one more lane in each margin: its Cards get narrower, and
  # the drawing still takes the width of the drawer. A wider drawing keeps its width, the container size of the theme.
  defp draw(graph, columns, extra) do
    geometry = geometry(columns, extra)
    best = solve(graph, geometry)

    if best.faults > 0 and columns == 1 and extra < @extra_lanes,
      do: draw(graph, columns, extra + 1),
      else: result(best, graph, geometry)
  end

  # ---------- the graph ----------

  # The Cards, the edges that point down (a back edge of a cycle is left out), the Cards each Card waits on and the
  # Cards that wait on it, and the ends of the chains: each Card with an edge to the milestone, and each Card that no
  # drawn Card waits on.
  defp graph(order, edges, height) do
    ids = Enum.uniq(order)
    index = ids |> Enum.with_index() |> Map.new()
    drawn = acyclic(ids, card_edges(edges, index))

    %{
      ids: ids,
      index: index,
      edges: drawn,
      preds: group(drawn, fn {from, to} -> {to, from} end, index),
      succs: group(drawn, fn {from, to} -> {from, to} end, index),
      sinks: sinks(ids, edges, drawn),
      height: Map.new(ids, &{&1, height.(&1)})
    }
  end

  # The edges between two Cards of the graph, each once.
  defp card_edges(edges, index),
    do:
      for(
        {from, to} <- edges,
        to != :milestone and from != to,
        Map.has_key?(index, from) and Map.has_key?(index, to),
        uniq: true,
        do: {from, to}
      )

  # The ends of the chains: each Card with an edge to the milestone, and each Card that no drawn Card waits on.
  defp sinks(ids, edges, drawn) do
    out = MapSet.new(for {from, _to} <- drawn, do: from)
    ends = MapSet.new(for {from, :milestone} <- edges, do: from)
    Enum.filter(ids, &(MapSet.member?(ends, &1) or not MapSet.member?(out, &1)))
  end

  defp group(edges, pair, index) do
    edges
    |> Enum.map(pair)
    |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))
    |> Map.new(fn {key, values} -> {key, Enum.sort_by(Enum.uniq(values), &index[&1])} end)
  end

  # The edges with no cycle: a walk in the order of the Cards leaves out each edge back to a Card on its path.
  defp acyclic(ids, edges) do
    succs = Enum.group_by(edges, &elem(&1, 0), &elem(&1, 1))

    {kept, _seen} =
      Enum.reduce(ids, {MapSet.new(), MapSet.new()}, fn id, {kept, seen} ->
        visit(id, succs, MapSet.new(), kept, seen)
      end)

    Enum.filter(edges, &MapSet.member?(kept, &1))
  end

  defp visit(id, succs, path, kept, seen) do
    if MapSet.member?(seen, id) do
      {kept, seen}
    else
      path = MapSet.put(path, id)

      {kept, seen} =
        succs |> Map.get(id, []) |> Enum.reduce({kept, seen}, &follow(id, &1, &2, {succs, path}))

      {kept, MapSet.put(seen, id)}
    end
  end

  # The edge from `id` to `to`: kept and walked on, unless `to` is on the path, so the edge closes a cycle.
  defp follow(id, to, {kept, seen}, {succs, path}) do
    if MapSet.member?(path, to),
      do: {kept, seen},
      else: visit(to, succs, path, MapSet.put(kept, {id, to}), seen)
  end

  # ---------- the geometry of one width ----------

  defp geometry(columns, extra) do
    total = total(columns)
    margin = margin(columns, extra)
    width = if columns == 1, do: total - 2 * margin, else: @card_width
    col_x = fn c -> margin + c * (width + @gutter) end
    gutter = fn c -> col_x.(c) + width + div(@gutter, 2) end

    %{
      columns: columns,
      total: total,
      card: width,
      col_x: col_x,
      trunk: nil,
      trunks: trunks(columns, total, gutter),
      lanes: lanes(columns, total, gutter) ++ extra_lanes(columns, total, extra)
    }
  end

  # The places of the trunk: the middle gutter, then each margin; on a phone, the right margin, then the left one.
  defp trunks(1, total, _gutter), do: [total - 6, 6]
  defp trunks(columns, total, gutter), do: [gutter.(div(columns - 1, 2)), total - 6, 6]

  # The lanes of the lines that skip rows, each `{x, outer?}`, 12 px apart: three in each gutter, and one in each
  # margin; on a phone, two in each margin, and the ones that `extra_lanes/3` adds.
  defp lanes(1, total, _gutter),
    do: [{6, false}, {18, false}, {total - 18, false}, {total - 6, false}]

  defp lanes(columns, total, gutter),
    do:
      for(c <- 0..(columns - 2), dx <- [-12, 0, 12], do: {gutter.(c) + dx, false}) ++
        [{6, true}, {total - 6, true}]

  # The lanes that a phone drawing adds, `extra` in each margin, each nearer the Cards than the lanes before it.
  defp extra_lanes(1, total, extra) when extra > 0,
    do: for(e <- 1..extra, x <- [18 + 12 * e, total - 18 - 12 * e], do: {x, false})

  defp extra_lanes(_columns, _total, _extra), do: []

  defp empty(geometry) do
    %{
      columns: geometry.columns,
      width: geometry.total,
      height: @gap + @end_height,
      boxes: %{},
      milestone: %{x: 0, y: @gap, w: geometry.total, h: @end_height},
      lines: [],
      heads: [],
      faults: 0
    }
  end

  # ---------- layers and rows ----------

  # The layer of each Card. By the rule `:down`, a Card stands one layer after the last Card it waits on, and a Card
  # that waits on none just above the first Card that waits on it. By the rule `:up`, each Card stands as low as it can:
  # one layer above the first Card that waits on it. A Card with no edge to another Card stands in the last layer.
  defp levels(graph, rule) do
    linked = MapSet.new(Enum.flat_map(graph.edges, &Tuple.to_list/1))
    level = depths(graph, rule, linked)
    last = linked |> Enum.map(&level[&1]) |> Enum.max(fn -> 0 end)
    Map.new(level, fn {id, d} -> {id, level(graph, rule, {id, d}, {linked, level, last})} end)
  end

  # The depth of each Card by `rule`: the longest chain down to it, or the longest chain under it counted from the top.
  defp depths(graph, :down, _linked), do: longest(graph.ids, graph.edges)

  defp depths(graph, :up, linked) do
    depth = longest(graph.ids, for({from, to} <- graph.edges, do: {to, from}))
    deepest = linked |> Enum.map(&depth[&1]) |> Enum.max(fn -> 0 end)
    Map.new(depth, fn {id, d} -> {id, deepest - d} end)
  end

  defp level(graph, rule, {id, d}, {linked, level, last}) do
    cond do
      not MapSet.member?(linked, id) -> last
      rule == :up or Map.has_key?(graph.preds, id) -> d
      true -> (graph.succs[id] |> Enum.map(&level[&1]) |> Enum.min()) - 1
    end
  end

  # The length of the longest chain of `pairs` that ends at each Card.
  defp longest(ids, pairs) do
    Enum.reduce_while(1..length(ids), Map.new(ids, &{&1, 0}), fn _round, depth ->
      next = Enum.reduce(pairs, depth, &deeper/2)
      if next == depth, do: {:halt, depth}, else: {:cont, next}
    end)
  end

  defp deeper({from, to}, depth),
    do: if(depth[from] + 1 > depth[to], do: Map.put(depth, to, depth[from] + 1), else: depth)

  # The first rows: each layer in the order of the middle column of the Cards it waits on, folded into rows of
  # `columns`. In a layer of many rows, a Card that waits on no Card stands last, and before it a Card that another Card
  # waits on, next to the layer below. A row with fewer Cards stands at the free columns nearest their middle.
  defp first_rows(graph, levels, p) do
    last = levels |> Map.values() |> Enum.max()

    0..last
    |> Enum.reduce({[], %{}}, &fold_level(graph, {&1, levels, p}, &2))
    |> elem(0)
  end

  # The rows of one layer, after the rows above it, and the column of each Card placed so far.
  defp fold_level(graph, {level, levels, p}, {rows, col}) do
    mid = &middle(graph, &1, col, p)

    graph.ids
    |> Enum.filter(&(levels[&1] == level))
    |> Enum.sort_by(&rank(graph, &1, mid))
    |> Enum.chunk_every(p)
    |> Enum.reduce({rows, col}, &fold_part(&1, &2, {level, p, mid}))
  end

  # A Card that waits on no Card last, before it a Card that another Card waits on, each by its middle and its order.
  defp rank(graph, card, mid),
    do:
      {not Map.has_key?(graph.preds, card), Map.has_key?(graph.succs, card), mid.(card),
       graph.index[card]}

  defp fold_part(part, {rows, col}, {level, p, mid}) do
    start = if length(part) == p, do: 0, else: best_start(part, p, mid)
    slots = List.duplicate(nil, start) ++ part ++ List.duplicate(nil, p - start - length(part))

    {rows ++ [%{level: level, slots: slots}],
     Map.merge(col, part |> Enum.with_index(start) |> Map.new())}
  end

  # The middle column of the Cards that `card` waits on, of those placed; the middle of the row for none.
  defp middle(graph, card, col, p) do
    case for(from <- Map.get(graph.preds, card, []), Map.has_key?(col, from), do: col[from]) do
      [] -> (p - 1) / 2
      cols -> Enum.sum(cols) / length(cols)
    end
  end

  defp best_start(part, p, mid) do
    Enum.min_by(0..(p - length(part)), fn s ->
      part |> Enum.with_index() |> Enum.map(fn {k, j} -> abs(s + j - mid.(k)) end) |> Enum.sum()
    end)
  end

  # ---------- the search ----------

  # The rows of the fewest crossings: swaps of two places of a layer while the score falls. The first search picks each
  # lane by a quick rule, and the full choice of the lanes (`Routes.route/4`) draws its best rows. While lines still
  # cross, a search with the full choice of the lanes goes on, then one with the lanes of the outer margins too. The
  # trunk runs down the middle gutter (on a phone, the right margin); while lines still cross, the search tries it in a
  # margin, and then each Card as low as it can stand.
  defp solve(graph, geometry) do
    for(rule <- [:down, :up], trunk <- geometry.trunks, do: {rule, trunk})
    |> Enum.reduce_while({nil, @budget}, fn {rule, trunk}, {best, budget} ->
      rows = first_rows(graph, levels(graph, rule), geometry.columns)

      {found, budget} =
        search(rows, %{graph: graph, geometry: %{geometry | trunk: trunk}}, budget)

      best = better(best, found)

      if best.faults == 0 or budget <= 0,
        do: {:halt, {best, budget}},
        else: {:cont, {best, budget}}
    end)
    |> elem(0)
  end

  defp better(nil, found), do: found
  defp better(best, found), do: if(found.score < best.score, do: found, else: best)

  defp search(rows, s, budget) do
    [%{outer: false, quick: true}, %{outer: false, quick: false}, %{outer: true, quick: false}]
    |> Enum.reduce_while({rows, nil, budget}, fn mode, {rows, best, budget} ->
      {rows, _found, budget} = improve(rows, Map.put(s, :mode, mode), budget)
      drawn = Routes.route(rows, s.graph, s.geometry, %{mode | quick: false})
      best = better(best, drawn)
      next = {rows, best, budget - drawn.cost}
      if best.faults == 0 or budget - drawn.cost <= 0, do: {:halt, next}, else: {:cont, next}
    end)
    |> then(fn {_rows, best, budget} -> {best, budget} end)
  end

  defp improve(rows, s, budget) do
    best = Routes.route(rows, s.graph, s.geometry, s.mode)
    pass(rows, best, s, @passes, budget - best.cost)
  end

  defp pass(rows, best, _s, left, budget) when left == 0 or budget <= 0, do: {rows, best, budget}

  defp pass(rows, best, s, left, budget) do
    {next_rows, next_best, budget} =
      rows
      |> places_by_level()
      |> Enum.reduce({rows, best, budget}, &swap_all(&1, &2, s))

    if next_rows == rows,
      do: {rows, best, budget},
      else: pass(next_rows, next_best, s, left - 1, budget)
  end

  defp places_by_level(rows) do
    rows
    |> Enum.with_index()
    |> Enum.group_by(fn {row, _i} -> row.level end, fn {row, i} ->
      for c <- 0..(length(row.slots) - 1), do: {i, c}
    end)
    |> Enum.sort()
    |> Enum.map(fn {_level, places} -> List.flatten(places) end)
  end

  defp swap_all(places, acc, s) do
    for({a, i} <- Enum.with_index(places), b <- Enum.drop(places, i + 1), do: {a, b})
    |> Enum.reduce(acc, &try_swap(&1, &2, s))
  end

  # The swap of the Cards of two places, kept when it scores better.
  defp try_swap({a, b}, {rows, best, budget} = acc, s) do
    x = slot(rows, a)
    y = slot(rows, b)
    next = rows |> put_slot(a, y) |> put_slot(b, x)

    if budget <= 0 or not useful?(s.graph, {a, x}, {b, y}) or empty_row?(next) do
      acc
    else
      tried = Routes.route(next, s.graph, s.geometry, s.mode)
      budget = budget - tried.cost
      if tried.score < best.score - 1.0e-6, do: {next, tried, budget}, else: {rows, best, budget}
    end
  end

  # A swap that can change the picture: two Cards that draw differently, and a Card moves to an empty place only in its
  # own row, so each row of a layer stays full.
  defp useful?(graph, {a, x}, {b, y}),
    do:
      x != y and not same?(graph, x, y) and
        not ((x == nil or y == nil) and elem(a, 0) != elem(b, 0))

  defp empty_row?(rows), do: Enum.any?(rows, fn row -> Enum.all?(row.slots, &is_nil/1) end)

  # Two Cards with the same edges and the same height draw the same picture in each other's place.
  defp same?(_graph, nil, _y), do: false
  defp same?(_graph, _x, nil), do: false

  defp same?(graph, x, y),
    do:
      Map.get(graph.preds, x, []) == Map.get(graph.preds, y, []) and
        Map.get(graph.succs, x, []) == Map.get(graph.succs, y, []) and
        x in graph.sinks == y in graph.sinks and graph.height[x] == graph.height[y]

  defp slot(rows, {i, c}), do: rows |> Enum.at(i) |> Map.fetch!(:slots) |> Enum.at(c)

  defp put_slot(rows, {i, c}, value),
    do:
      List.update_at(rows, i, fn row -> %{row | slots: List.replace_at(row.slots, c, value)} end)

  # ---------- the result ----------

  defp result(best, graph, geometry) do
    heads =
      (for(t <- graph.ids, Map.has_key?(graph.preds, t), do: t) ++ [:milestone])
      |> Enum.map(fn
        :milestone -> %{to: :milestone, x: best.trunk, y: best.ms_top}
        t -> %{to: t, x: best.where[t].x, y: elem(best.row_top, best.where[t].row)}
      end)

    %{
      columns: geometry.columns,
      width: geometry.total,
      height: best.ms_top + @end_height,
      boxes: best.boxes,
      milestone: %{x: 0, y: best.ms_top, w: geometry.total, h: @end_height},
      lines: for(line <- best.lines, do: Map.put(line, :d, Lines.rounded(line.points))),
      heads: heads,
      faults: best.faults
    }
  end
end
