defmodule ConductorWeb.MilestoneLayout.Routes do
  @moduledoc """
  The routing of the lines of a milestone graph (`ConductorWeb.MilestoneLayout`, conductor#485) for one placing of
  its Cards in rows: the lane of each Card whose lines skip rows, the tracks of each gap, and the points of each line.

  A horizontal segment runs only in a gap under a row, and a vertical one only at the middle of a Card's edge or in a
  lane of a gutter or a margin, so no line passes behind a Card. In a gap, the lines into one Card share one track (a
  net); a net whose line drops into the span of another stands above it, and a net whose line leaves down through the
  span of another stands under it. Each end of a chain joins the trunk, which runs down to the milestone node.
  """

  alias ConductorWeb.MilestoneLayout.Lines

  @gap 16
  # Two tracks of a gap stand as far apart as two lines must (`Lines.apart/0`).
  @track 12

  @typedoc "How the search routes: with the lanes of the outer margins or not, and with the quick or the full choice of each lane."
  @type mode :: %{outer: boolean(), quick: boolean()}

  @doc """
  The drawing of `rows` (each `%{level, slots}`) of `graph` at `geometry`, in `mode`: its lines, the box of each Card,
  the place of each Card, the top of each row and of the milestone node, its faults (`Lines.faults/1`), its score
  (fewer faults, then shorter lines, then a lower graph) and its cost, in drawings of the paths. The full choice of a
  lane tries each free lane and keeps the one of the fewest faults; the quick one takes the free lane nearest the
  Card's lines.
  """
  @spec route([map()], map(), map(), mode()) :: map()
  def route(rows, graph, geometry, %{outer: outer, quick: quick}) do
    ctx = context(rows, graph, geometry, outer)
    sources = sources(ctx)
    drawing = ctx |> lanes(sources, quick) |> then(&paths(ctx, &1, MapSet.new()))
    cost = if quick, do: 1, else: 1 + length(sources) * length(ctx.candidates)

    Map.merge(drawing, %{
      score: drawing.faults * 1000 + drawing.length / 100 + drawing.ms_top / 10,
      cost: cost * scale(length(graph.ids)),
      trunk: geometry.trunk
    })
  end

  defp context(rows, graph, geometry, outer) do
    where = where(rows, geometry)

    %{
      rows: rows,
      graph: graph,
      geometry: geometry,
      where: where,
      skips: skips(graph, where),
      trunk_start: graph.sinks |> Enum.map(&where[&1].row) |> Enum.min(),
      candidates: for({x, out?} <- geometry.lanes, outer or not out?, do: {x, out?})
    }
  end

  # The weight of one drawing of the paths: the drawing and its count of faults grow with the square of the Cards.
  defp scale(cards), do: max(1, div(cards * cards, 100))

  # The row, the column and the middle of each Card.
  defp where(rows, geometry),
    do:
      for(
        {row, r} <- Enum.with_index(rows),
        {card, c} <- Enum.with_index(row.slots),
        card != nil,
        into: %{},
        do: {card, %{row: r, col: c, x: geometry.col_x.(c) + geometry.card / 2}}
      )

  # The Cards that each Card's lines skip a row to reach.
  defp skips(graph, where),
    do:
      for(
        {from, to} <- graph.edges,
        where[to].row - where[from].row > 1,
        reduce: %{},
        do: (acc -> Map.update(acc, from, [to], &(&1 ++ [to])))
      )

  # The Cards whose lines skip rows, the longest lane first.
  defp sources(ctx) do
    ctx.skips
    |> Map.keys()
    |> Enum.sort_by(&{-(span(ctx, &1) - ctx.where[&1].row), ctx.graph.index[&1]})
  end

  defp span(ctx, s), do: ctx.skips[s] |> Enum.map(&ctx.where[&1].row) |> Enum.max()

  # ---------- the lanes ----------

  # The lane of each Card of `sources`, the longest first; a Card whose lane is not picked yet stands in the lane
  # farthest from the trunk, and its lines count no fault.
  defp lanes(ctx, sources, quick) do
    {first, _out?} = Enum.max_by(ctx.candidates, fn {x, _} -> abs(x - ctx.geometry.trunk) end)

    lanes =
      Map.new(sources, fn s -> {s, %{x: first, a: ctx.where[s].row, b: span(ctx, s) - 1}} end)

    busy = [%{x: ctx.geometry.trunk, a: ctx.trunk_start, b: length(ctx.rows)}]

    sources
    |> Enum.reduce({lanes, busy, MapSet.new(sources)}, &place_lane(ctx, &1, &2, quick))
    |> elem(0)
  end

  defp place_lane(ctx, s, {lanes, busy, left}, quick) do
    left = MapSet.delete(left, s)
    lane = lanes[s]
    lane = %{lane | x: pick(ctx, {s, lanes, left}, free(ctx, busy, lane), quick)}
    {Map.put(lanes, s, lane), [lane | busy], left}
  end

  # The lanes that no placed lane or the trunk holds over the rows of `lane`.
  defp free(ctx, busy, lane),
    do:
      for(
        {x, out?} <- ctx.candidates,
        not Enum.any?(
          busy,
          &(abs(&1.x - x) < Lines.apart() and not (lane.b < &1.a or lane.a > &1.b))
        ),
        do: {x, out?}
      )

  defp pick(ctx, _placing, [], _quick), do: ctx.candidates |> hd() |> elem(0)

  defp pick(ctx, {s, lanes, left}, free, quick) do
    rule = rule(ctx, s, free)

    free
    |> Enum.map(fn {x, _out?} ->
      faults =
        if quick, do: 0, else: paths(ctx, Map.update!(lanes, s, &%{&1 | x: x}), left).faults

      {faults * 10_000 + rule[x], x}
    end)
    |> Enum.min()
    |> elem(1)
  end

  # The quick rule: on a phone, the outermost free lane, so the longest line runs outside the shorter ones; on a wide
  # screen, the free lane nearest the Card's lines, a margin last. It breaks the ties of the full choice.
  defp rule(ctx, s, free) do
    cards = [s | ctx.skips[s]]
    near = Enum.sum(for(c <- cards, do: ctx.where[c].x)) / length(cards)

    free
    |> Enum.with_index()
    |> Map.new(fn {{x, out?}, i} ->
      {x, if(ctx.geometry.columns == 1, do: i, else: abs(x - near) + if(out?, do: 1000, else: 0))}
    end)
  end

  # ---------- the paths ----------

  # The paths of the lines with the lanes `lanes`; the faults count no line of a Card of `unplaced`, whose lane is not
  # picked yet.
  defp paths(ctx, lanes, unplaced) do
    gaps = for {row, r} <- Enum.with_index(ctx.rows), do: tracks(gap_nets(ctx, lanes, row, r))
    ys = heights(ctx, gaps)
    p = %{ctx: ctx, lanes: lanes, ys: ys, nets: gaps |> Enum.map(&elem(&1, 0)) |> List.to_tuple()}

    lines =
      Enum.map(ctx.graph.edges, &card_line(p, &1)) ++ Enum.map(ctx.graph.sinks, &end_line(p, &1))

    drawing(ctx, ys, lines, unplaced)
  end

  defp drawing(ctx, ys, lines, unplaced),
    do: %{
      lines: lines,
      boxes: Map.new(ctx.where, fn {k, w} -> {k, box(ctx, k, w, ys)} end),
      where: ctx.where,
      row_top: ys.row_top,
      ms_top: ys.ms_top,
      faults: lines |> Enum.reject(&MapSet.member?(unplaced, &1.from)) |> Lines.faults(),
      length: lines |> Enum.map(&Lines.length_of(&1.points)) |> Enum.sum()
    }

  defp box(ctx, k, w, ys),
    do: %{
      x: ctx.geometry.col_x.(w.col),
      y: elem(ys.row_top, w.row),
      w: ctx.geometry.card,
      h: ctx.graph.height[k]
    }

  # The nets of the gap under row `r`: the lines into each Card of the next row, the lines that leave a Card of the row
  # for its lane, and the ends of the chains that join the trunk.
  defp gap_nets(ctx, lanes, row, r),
    do: in_nets(ctx, lanes, r) ++ lane_nets(ctx, lanes, row, r) ++ trunk_nets(ctx, row, r)

  defp in_nets(ctx, _lanes, r) when r >= length(ctx.rows) - 1, do: []

  defp in_nets(ctx, lanes, r) do
    for t <- Enum.at(ctx.rows, r + 1).slots,
        t != nil,
        preds = Map.get(ctx.graph.preds, t, []),
        preds != [] do
      net({:in, t}, Enum.map(preds, &arrival(ctx, lanes, &1, r)), [ctx.where[t].x])
    end
  end

  # Where a line into the next row reaches the gap under row `r`: under its Card in that row, or down its lane.
  defp arrival(ctx, lanes, s, r),
    do: if(ctx.where[s].row == r, do: ctx.where[s].x, else: lanes[s].x)

  defp lane_nets(ctx, lanes, row, r),
    do:
      for(
        s <- row.slots,
        s != nil,
        lane = lanes[s],
        lane != nil and lane.a == r,
        do: net({:dep, s}, [ctx.where[s].x], [lane.x])
      )

  defp trunk_nets(ctx, _row, r) when r < ctx.trunk_start, do: []

  defp trunk_nets(ctx, row, r) do
    trunk = ctx.geometry.trunk
    ends = for k <- row.slots, k != nil, k in ctx.graph.sinks, do: ctx.where[k].x
    [net({:ms, r}, ends ++ if(r > ctx.trunk_start, do: [trunk], else: []), [trunk])]
  end

  defp net(id, top, bot) do
    {lo, hi} = Enum.min_max(top ++ bot)
    %{id: id, top: top, bot: bot, lo: lo, hi: hi, flat: hi - lo < 1, track: 0}
  end

  # The top of each row and of each gap, and of the milestone node: each gap grows with its tracks.
  defp heights(ctx, gaps) do
    {row_top, gap_top, ms_top} =
      ctx.rows
      |> Enum.map(&row_height(ctx, &1))
      |> Enum.zip(gaps)
      |> Enum.reduce({[], [], 0}, &stack/2)

    %{row_top: tops(row_top), gap_top: tops(gap_top), ms_top: ms_top}
  end

  # A row of height `h` and the gap of `count` tracks under it, on the rows and gaps above them.
  defp stack({h, {_nets, count}}, {rt, gt, y}),
    do: {[y | rt], [y + h | gt], y + h + @gap + @track * count}

  defp tops(reversed), do: reversed |> Enum.reverse() |> List.to_tuple()

  defp row_height(ctx, row),
    do: row.slots |> Enum.reject(&is_nil/1) |> Enum.map(&ctx.graph.height[&1]) |> Enum.max()

  defp net_of(p, r, id), do: p.nets |> elem(r) |> Map.fetch!(id)

  # The height of a net's track in gap `r`. A line into its lane or into the trunk always turns, so its net has a track.
  defp track_y(p, r, net), do: elem(p.ys.gap_top, r) + 9 + @track * net.track

  defp top(p, k), do: elem(p.ys.row_top, p.ctx.where[k].row)
  defp bottom(p, k), do: top(p, k) + p.ctx.graph.height[k]

  # The line from a Card to the Card that waits on it: down into the gap, across, and down into the Card; or, when it
  # skips rows, across to its lane, down the lane, and across into the Card.
  defp card_line(p, {s, t}) do
    rs = p.ctx.where[s].row
    rt = p.ctx.where[t].row
    arrive = net_of(p, rt - 1, {:in, t})

    head =
      if rt - rs == 1,
        do: [{p.ctx.where[s].x, bottom(p, s)}],
        else: to_lane(p, s, rs)

    {x, _y} = List.last(head)
    %{from: s, to: t, points: Lines.simplify(head ++ into(p, {t, rt}, arrive, x))}
  end

  defp to_lane(p, s, rs) do
    {xs, lane} = {p.ctx.where[s].x, p.lanes[s].x}
    y = track_y(p, rs, net_of(p, rs, {:dep, s}))
    [{xs, bottom(p, s)}, {xs, y}, {lane, y}]
  end

  # The end of a line into `t` from the left edge `x`: down to its net's track, across, then down into the Card; a
  # flat net goes straight down.
  defp into(p, {t, _rt}, %{flat: true}, x), do: [{x, top(p, t)}]

  defp into(p, {t, rt}, arrive, x) do
    y = track_y(p, rt - 1, arrive)
    xt = p.ctx.where[t].x
    [{x, y}, {xt, y}, {xt, top(p, t)}]
  end

  # A line that ends a chain: down into the gap, across to the trunk, and down the trunk into the milestone node.
  defp end_line(p, k) do
    r = p.ctx.where[k].row
    y = track_y(p, r, net_of(p, r, {:ms, r}))
    {x, trunk} = {p.ctx.where[k].x, p.ctx.geometry.trunk}

    %{
      from: k,
      to: :milestone,
      points: Lines.simplify([{x, bottom(p, k)}, {x, y}, {trunk, y}, {trunk, p.ys.ms_top}])
    }
  end

  # ---------- the tracks ----------

  # The tracks of one gap: nets of no overlap share a track. Gives the nets by id, with the count of tracks.
  defp tracks(nets) do
    hz = Enum.reject(nets, & &1.flat)
    placed = place(hz, Map.new(hz, &{&1.id, above(hz, &1)}), %{}, 0)
    count = if placed == %{}, do: 0, else: (placed |> Map.values() |> Enum.max()) + 1

    {Map.new(nets, fn net -> {net.id, %{net | track: Map.get(placed, net.id, 0)}} end), count}
  end

  # Each net that must stand above `b`: a net whose line drops into b's span, and a net under whose span b's own line
  # leaves down.
  defp above(hz, b),
    do:
      for(a <- hz, a.id != b.id, ends_in?(a.top, b, b.top), do: a.id) ++
        for(a <- hz, a.id != b.id, ends_in?(b.bot, a, a.bot), do: a.id)

  # One of the points `xs` stands inside the span of `net`, where `own`, the points of the same side of `net`, has none.
  defp ends_in?(xs, net, own),
    do: Enum.any?(xs, fn x -> inside?(x, net) and not Enum.any?(own, &(abs(&1 - x) < 1)) end)

  defp inside?(x, net), do: x > net.lo - 1 and x < net.hi + 1

  # Track by track: the nets whose nets above stand on an earlier track, packed from the left; when none is ready (a
  # cycle), the net of the fewest nets above that wait.
  defp place(hz, above, placed, t) do
    case Enum.reject(hz, &Map.has_key?(placed, &1.id)) do
      [] -> placed
      left -> place(hz, above, pack(ready(left, above, placed, t), placed, t), t + 1)
    end
  end

  defp ready(left, above, placed, t) do
    case Enum.filter(left, fn n ->
           Enum.all?(above[n.id], &(Map.has_key?(placed, &1) and placed[&1] < t))
         end) do
      [] ->
        [Enum.min_by(left, fn n -> Enum.count(above[n.id], &(not Map.has_key?(placed, &1))) end)]

      ready ->
        ready
    end
  end

  defp pack(ready, placed, t) do
    ready
    |> Enum.sort_by(& &1.lo)
    |> Enum.reduce({placed, :none}, fn n, {placed, right} ->
      if right == :none or n.lo >= right + Lines.apart(),
        do: {Map.put(placed, n.id, t), n.hi},
        else: {placed, right}
    end)
    |> elem(0)
  end
end
