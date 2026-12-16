defmodule ConductorWeb.MilestoneLayout do
  @moduledoc """
  The layout of the milestone graph of the dependency tray (conductor#476): where each Card and the milestone node
  stand, and the path of each arrow. It is a pure function of the order of the Cards and the edges, so the server draws
  the whole graph as one SVG and the page needs no script to measure the Cards.

  An edge is `{waited_on, waiter}`, and `{card, :milestone}` ends a chain in the milestone node. The Cards stand in
  levels: a Card that waits on no Card of the graph stands in the first level, and each other Card one level after the
  last Card it waits on. The milestone node stands alone after the last level, so every chain flows into it. In a
  level, a Card stands near the middle of the Cards it waits on, which keeps the arrows short. A cycle of dependencies
  cannot push a Card past the number of Cards.

  Three directions draw the same levels:

  - `:across`, on a wide tray: each level is a column, from left to right, and the milestone node stands right of the
    last column, in the middle of the graph's height.
  - `:rows`, on a wide tray when a level holds more than 8 Cards (`wide/2`): each level is a band, from top to
    bottom, with six Cards in each row of a band, and the milestone node stands under the last band. So a milestone of
    many Cards with no dependency keeps a short graph.
  - `:down`, on a phone: as `:rows`, with two Cards in each row. So the graph keeps the width of a phone, and only its
    height grows.
  """

  @pad 8
  @end_width 200
  @end_height 64

  @tallest_column 8

  @sizes %{
    across: %{w: 184, h: 48, gap_x: 56, gap_y: 12},
    rows: %{w: 184, h: 48, gap_x: 12, gap_y: 10, band: 40, per_row: 6},
    down: %{w: 150, h: 48, gap_x: 12, gap_y: 10, band: 40, per_row: 2}
  }

  @typedoc "Where a node stands: its left and top edge, its width and its height, in px."
  @type box :: %{x: integer(), y: integer(), w: integer(), h: integer()}

  @typedoc "The direction of the levels: left to right, or top to bottom in wide or narrow rows."
  @type direction :: :across | :rows | :down

  @typedoc "The layout of a milestone graph."
  @type t :: %{
          direction: direction(),
          boxes: %{(term() | :milestone) => box()},
          paths: [{{term(), term() | :milestone}, String.t()}],
          width: integer(),
          height: integer()
        }

  @doc """
  The layout of the Cards of `order` and of the milestone node, from `edges`, in `direction`: the box of each node, and
  the SVG path of each edge, from the Card waited on to the node that waits.
  """
  @spec layout([term()], [{term(), term()}], direction()) :: t()
  def layout(order, edges, direction \\ :across) do
    card_edges = Enum.reject(edges, &match?({_from, :milestone}, &1))
    levels = levels(order, depths(order, card_edges), card_edges)
    {boxes, width, height} = place(direction, levels, @sizes[direction])

    %{
      direction: direction,
      boxes: boxes,
      paths: for({from, to} = edge <- edges, do: {edge, path(direction, boxes[from], boxes[to])}),
      width: width,
      height: height
    }
  end

  @doc """
  The direction of the graph on a wide tray: `:across`, or `:rows` when one level would make a column of more than
  #{@tallest_column} Cards.
  """
  @spec wide([term()], [{term(), term()}]) :: :across | :rows
  def wide(order, edges) do
    card_edges = Enum.reject(edges, &match?({_from, :milestone}, &1))

    tallest =
      order
      |> depths(card_edges)
      |> Map.values()
      |> Enum.frequencies()
      |> Map.values()
      |> Enum.max(fn -> 0 end)

    if tallest > @tallest_column, do: :rows, else: :across
  end

  # Across: one column of each level, each in the middle of the graph's height; the milestone node right of them.
  defp place(:across, levels, size) do
    rows = levels |> Enum.map(&length/1) |> Enum.max(fn -> 0 end)
    height = max(span(rows, size.h, size.gap_y), @end_height) + 2 * @pad

    boxes =
      levels
      |> Enum.with_index()
      |> Enum.flat_map(fn {level, i} -> column(level, column_x(i, size), height, size) end)
      |> Map.new()

    end_x = column_x(length(levels), size)
    end_box = %{x: end_x, y: div(height - @end_height, 2), w: @end_width, h: @end_height}
    {Map.put(boxes, :milestone, end_box), end_x + @end_width + @pad, height}
  end

  # Rows and down: one band of each level, each row of a band in the middle of the width; the milestone node under them.
  defp place(_rows_or_down, levels, size) do
    width = max(span(size.per_row, size.w, size.gap_x), @end_width) + 2 * @pad

    {boxes, bottom} =
      Enum.reduce(levels, {%{}, @pad}, fn level, {boxes, top} ->
        rows = Enum.chunk_every(level, size.per_row)
        next = top + span(length(rows), size.h, size.gap_y) + size.band
        {Map.merge(boxes, band(rows, top, width, size)), next}
      end)

    end_box = %{x: div(width - @end_width, 2), y: bottom, w: @end_width, h: @end_height}
    {Map.put(boxes, :milestone, end_box), width, bottom + @end_height + @pad}
  end

  defp column_x(i, size), do: @pad + i * (size.w + size.gap_x)

  # The boxes of one column at `x`, in the middle of `height`.
  defp column(level, x, height, size) do
    top = div(height - span(length(level), size.h, size.gap_y), 2)

    for {card, j} <- Enum.with_index(level),
        do: {card, box(x, top + j * (size.h + size.gap_y), size)}
  end

  # The boxes of the rows of one band, from `top`, each row in the middle of `width`.
  defp band(rows, top, width, size) do
    for {row, i} <- Enum.with_index(rows),
        left = div(width - span(length(row), size.w, size.gap_x), 2),
        {card, j} <- Enum.with_index(row),
        into: %{},
        do: {card, box(left + j * (size.w + size.gap_x), top + i * (size.h + size.gap_y), size)}
  end

  # The length of `count` boxes of `length` in a line, with `gap` between them.
  defp span(0, _length, _gap), do: 0
  defp span(count, length, gap), do: count * (length + gap) - gap

  defp box(x, y, size), do: %{x: x, y: y, w: size.w, h: size.h}

  # The level of each Card: the longest chain of Cards it waits on. Each round moves a Card past the Cards it waits on;
  # as many rounds as Cards end even a cycle.
  defp depths(order, edges) do
    start = Map.new(order, &{&1, 0})

    Enum.reduce_while(1..max(length(order), 1), start, fn _round, depth ->
      next = Enum.reduce(edges, depth, &deeper/2)
      if next == depth, do: {:halt, depth}, else: {:cont, next}
    end)
  end

  defp deeper({from, to}, depth),
    do: if(depth[from] + 1 > depth[to], do: Map.put(depth, to, depth[from] + 1), else: depth)

  # The Cards of each level, in order. A Card stands near the middle place of the Cards it waits on; a Card that waits
  # on none keeps the order of `order`.
  defp levels([], _depths, _edges), do: []

  defp levels(order, depths, edges) do
    last = depths |> Map.values() |> Enum.max()
    index = order |> Enum.with_index() |> Map.new()

    0..last
    |> Enum.reduce({[], %{}}, fn depth, {levels, places} ->
      level = level(order, depth, depths, &{middle(&1, edges, places), index[&1]})
      {[level | levels], level |> Enum.with_index() |> Map.new() |> Map.merge(places)}
    end)
    |> elem(0)
    |> Enum.reverse()
    |> Enum.reject(&(&1 == []))
  end

  defp level(order, depth, depths, rank),
    do: order |> Enum.filter(&(depths[&1] == depth)) |> Enum.sort_by(rank)

  # The middle place of the Cards that `card` waits on, in the levels before it; 0 for none.
  defp middle(card, edges, places) do
    case for({from, ^card} <- edges, Map.has_key?(places, from), do: places[from]) do
      [] -> 0
      before -> Enum.sum(before) / length(before)
    end
  end

  # A smooth arrow from the Card waited on to the node that waits: across, from the middle of the right edge to the
  # middle of the left edge; down, from the middle of the bottom edge to the middle of the top edge.
  defp path(:across, from, to) do
    {x1, y1} = {from.x + from.w, from.y + div(from.h, 2)}
    {x2, y2} = {to.x - 2, to.y + div(to.h, 2)}
    "M#{x1},#{y1} C#{x1 + 28},#{y1} #{x2 - 28},#{y2} #{x2},#{y2}"
  end

  defp path(_rows_or_down, from, to) do
    {x1, y1} = {from.x + div(from.w, 2), from.y + from.h}
    {x2, y2} = {to.x + div(to.w, 2), to.y - 2}
    "M#{x1},#{y1} C#{x1},#{y1 + 20} #{x2},#{y2 - 20} #{x2},#{y2}"
  end
end
