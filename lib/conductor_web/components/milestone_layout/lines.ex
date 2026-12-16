defmodule ConductorWeb.MilestoneLayout.Lines do
  @moduledoc """
  The lines of a milestone graph (`ConductorWeb.MilestoneLayout`, conductor#485) as points and as SVG paths: the faults
  of a drawing that the search counts, the length of a line, its points with no repeat, and its path with a round
  corner at each turn.
  """

  @radius 4
  @apart 12

  @typedoc "A point of a line, in px."
  @type point :: {number(), number()}

  @typedoc "A line: the Card it leaves, the node it enters, and its points."
  @type line :: %{
          required(:from) => term(),
          required(:to) => term(),
          required(:points) => [point()]
        }

  @doc """
  How far apart two lines of different edges stay, in px: two parallel segments of lines of no shared Card never run
  closer than this, side by side or end to end on one line, so two lines never read as one link (conductor#485).
  """
  @spec apart() :: pos_integer()
  def apart, do: @apart

  @doc """
  The faults of a drawing of `lines`: each pair of segments of two lines of no shared Card that touch, or that run
  parallel closer than `apart/0`, and each segment that is neither horizontal nor vertical. The search keeps the
  drawing of the fewest. No line enters a Card by construction (`ConductorWeb.MilestoneLayout.Routes`); the layout test
  checks the drawings with its own code.
  """
  @spec faults([line()]) :: non_neg_integer()
  def faults(lines) do
    {h, v, oblique} = lines |> segments() |> Enum.reduce({[], [], 0}, &sort_segment/2)
    oblique + close(h) + close(v) + across(h, v)
  end

  # Segments of one kind come close only within `apart/0` of each other: each in a band of that height or left edge,
  # against the segments of its own band and of the next one.
  defp close(segments) do
    bands = Enum.group_by(segments, &floor(elem(&1, 1) / @apart))

    bands
    |> Enum.map(fn {band, on} ->
      count_pairs(on) + count_between(on, Map.get(bands, band + 1, []))
    end)
    |> Enum.sum()
  end

  defp count_between(a, b), do: for(x <- a, y <- b, near?(x, y), reduce: 0, do: (n -> n + 1))

  # A horizontal and a vertical segment meet only where the vertical's left edge lies in the horizontal's span.
  defp across(h, v) do
    verticals = v |> Enum.group_by(&elem(&1, 1)) |> Enum.sort()
    h |> Enum.map(&meets(&1, verticals)) |> Enum.sum()
  end

  defp meets({:h, _y, l, r, _, _} = a, verticals) do
    for {x, at} <- verticals,
        x >= l - 0.5 and x <= r + 0.5,
        b <- at,
        crosses?(a, b),
        reduce: 0,
        do: (n -> n + 1)
  end

  # Each segment as `{kind, fixed, low, high, from, to}`: a horizontal one at the height `fixed` from `low` to `high`,
  # a vertical one at the left edge `fixed`.
  defp segments(lines),
    do:
      for(
        line <- lines,
        [a, b] <- Enum.chunk_every(line.points, 2, 1, :discard),
        do: segment(a, b, {line.from, line.to})
      )

  defp segment({x1, y1}, {x2, y2}, {from, to}) when abs(y1 - y2) < 0.01,
    do: {:h, y1, min(x1, x2), max(x1, x2), from, to}

  defp segment({x1, y1}, {x2, y2}, {from, to}) when abs(x1 - x2) < 0.01,
    do: {:v, x1, min(y1, y2), max(y1, y2), from, to}

  defp segment(_a, _b, {from, to}), do: {:o, 0, 0, 0, from, to}

  defp sort_segment({:h, _, _, _, _, _} = s, {h, v, o}), do: {[s | h], v, o}
  defp sort_segment({:v, _, _, _, _, _} = s, {h, v, o}), do: {h, [s | v], o}
  defp sort_segment(_s, {h, v, o}), do: {h, v, o + 1}

  defp count_pairs([]), do: 0
  defp count_pairs([a | rest]), do: Enum.count(rest, &near?(a, &1)) + count_pairs(rest)

  # Two parallel segments of lines of no shared Card closer than `apart/0`: side by side, or end to end on one line.
  defp near?({_, _, _, _, from, _}, {_, _, _, _, from, _}), do: false
  defp near?({_, _, _, _, _, to}, {_, _, _, _, _, to}), do: false

  defp near?({kind, c1, l1, h1, _, _}, {kind, c2, l2, h2, _, _}),
    do: abs(c1 - c2) < @apart and max(l1, l2) - min(h1, h2) < @apart

  # Two segments of lines of no shared Card touch: a horizontal and a vertical one meet, or two of one kind overlap on
  # one line.
  defp crosses?({_, _, _, _, from, _}, {_, _, _, _, from, _}), do: false
  defp crosses?({_, _, _, _, _, to}, {_, _, _, _, _, to}), do: false

  defp crosses?({:h, y, l, h, _, _}, {:v, x, t, u, _, _}),
    do: x >= l - 0.5 and x <= h + 0.5 and y >= t - 0.5 and y <= u + 0.5

  defp crosses?(_a, _b), do: false

  @doc "The length of a line through `points`, in px."
  @spec length_of([point()]) :: number()
  def length_of(points),
    do:
      points
      |> Enum.chunk_every(2, 1, :discard)
      |> Enum.map(fn [{x1, y1}, {x2, y2}] -> abs(x1 - x2) + abs(y1 - y2) end)
      |> Enum.sum()

  @doc "The points with no repeat and no point in the middle of a straight run."
  @spec simplify([point()]) :: [point()]
  def simplify(points) do
    points
    |> Enum.dedup_by(fn {x, y} -> {Float.round(x / 1, 2), Float.round(y / 1, 2)} end)
    |> drop_straight()
  end

  defp drop_straight([a, b, c | rest]) do
    if straight?(a, b, c),
      do: drop_straight([a, c | rest]),
      else: [a | drop_straight([b, c | rest])]
  end

  defp drop_straight(points), do: points

  defp straight?({x1, y1}, {x2, y2}, {x3, y3}),
    do:
      (abs(x1 - x2) < 0.01 and abs(x2 - x3) < 0.01) or
        (abs(y1 - y2) < 0.01 and abs(y2 - y3) < 0.01)

  @doc "An SVG path through `points` with a round corner of #{@radius} px at each turn."
  @spec rounded([point()]) :: String.t()
  def rounded([{x0, y0} | _] = points) do
    turns = points |> Enum.chunk_every(3, 1, :discard) |> Enum.map(&turn/1)
    {lx, ly} = List.last(points)
    "M#{num(x0)},#{num(y0)}" <> Enum.join(turns) <> " L#{num(lx)},#{num(ly)}"
  end

  defp turn([before, {x, y} = at, next]) do
    r = Enum.min([@radius, gap(before, at) / 2, gap(at, next) / 2])
    {ax, ay} = toward(at, before, r)
    {bx, by} = toward(at, next, r)
    " L#{num(ax)},#{num(ay)} Q#{num(x)},#{num(y)} #{num(bx)},#{num(by)}"
  end

  # The point `r` px from `at` toward `other`.
  defp toward({x, y}, {ox, oy}, r), do: {x + sign(ox - x) * r, y + sign(oy - y) * r}

  defp gap({x1, y1}, {x2, y2}), do: hypot(x2 - x1, y2 - y1)

  defp hypot(dx, dy), do: :math.sqrt(dx * dx + dy * dy)
  defp sign(v) when v > 0, do: 1
  defp sign(v) when v < 0, do: -1
  defp sign(_v), do: 0

  defp num(v) when is_integer(v), do: Integer.to_string(v)

  defp num(v) do
    rounded = Float.round(v / 1, 2)

    if rounded == trunc(rounded),
      do: Integer.to_string(trunc(rounded)),
      else: Float.to_string(rounded)
  end
end
