defmodule ConductorWeb.MilestoneDrawings do
  @moduledoc """
  The drawings of the milestone graphs of the Progress page (conductor#603, conductor#697): which graphs the page drew,
  which one it draws now in the background, and which drawers the Owner opened. A load draws no graph. After it, the
  page draws one graph at a time, in the order of `next/2`: the graph of each open milestone, and of each Shipped
  milestone only when the Owner opens its drawer. Each drawing is the four layouts of
  `ConductorWeb.LaneComponents.graph_layouts/1`, kept by its key, so a graph that stays the same keeps its drawing from
  one load to the next.
  """

  alias ConductorWeb.LaneComponents

  @typedoc """
  The drawings by their keys, the key that a task draws now (nil for none), the keys whose task crashed since the last
  load, and the ids of the open drawers.
  """
  @type t :: %{
          drawn: %{non_neg_integer() => list()},
          drawing: non_neg_integer() | nil,
          crashed: MapSet.t(),
          opened: MapSet.t()
        }

  @doc "No drawing yet, and no open drawer."
  @spec new() :: t()
  def new, do: %{drawn: %{}, drawing: nil, crashed: MapSet.new(), opened: MapSet.new()}

  @doc "The Owner opened the drawer `id`."
  @spec open(t(), String.t()) :: t()
  def open(drawings, id), do: %{drawings | opened: MapSet.put(drawings.opened, id)}

  @doc "The Owner closed the drawer `id`: it no longer goes to the front, and a Shipped graph needs no drawing."
  @spec close(t(), String.t()) :: t()
  def close(drawings, id), do: %{drawings | opened: MapSet.delete(drawings.opened, id)}

  @doc """
  `data` of the page (`ConductorWeb.ProgressRows.of/1`) with the drawing of each graph that `drawings` holds. A row
  with no drawing gets `layouts: :pending`: its drawer shows the skeleton of a graph.
  """
  @spec put(map(), t()) :: map()
  def put(data, %{drawn: drawn}) do
    put = fn rows ->
      Enum.map(rows, &Map.put(&1, :layouts, drawn[layout_key(&1.graph)] || :pending))
    end

    %{data | milestones: put.(data.milestones), shipped: put.(data.shipped)}
  end

  @doc """
  `drawings` with only the drawings of the graphs of `data`, the data of a new load. A graph whose task crashed gets
  one new try.
  """
  @spec keep(t(), map()) :: t()
  def keep(drawings, data) do
    keys = Enum.map(data.milestones ++ data.shipped, &layout_key(&1.graph))
    %{drawings | drawn: Map.take(drawings.drawn, keys), crashed: MapSet.new()}
  end

  @doc """
  The next graph of `data` to draw, with its key, and `drawings` with that key as drawn now; nil while a task draws a
  graph, or when no graph waits. The graph of a drawer that the Owner opened comes first, then those of the open
  milestones of the Cards in play, the Cards of the lanes, then those of the other open milestones, each in the order
  of its panel (conductor#697).
  """
  @spec next(t(), map()) :: {map(), non_neg_integer(), t()} | nil
  def next(%{drawing: nil} = drawings, data) do
    Enum.find_value(in_order(data, drawings.opened), fn row ->
      key = layout_key(row.graph)
      if waits?(drawings, key), do: {row.graph, key, %{drawings | drawing: key}}
    end)
  end

  def next(_drawings, _data), do: nil

  # The rows of the drawers `opened`, then the open milestones of the Cards in play, then every other open milestone.
  defp in_order(%{milestones: open, shipped: shipped}, opened) do
    {in_play, others} = Enum.split_with(open, &(&1.running > 0))
    Enum.filter(open ++ shipped, &(&1.id in opened)) ++ in_play ++ others
  end

  # The graph `key` has no drawing yet, and its task did not crash since the last load.
  defp waits?(%{drawn: drawn, crashed: crashed}, key),
    do: not is_map_key(drawn, key) and key not in crashed

  @doc "The task that drew the graph `key` ended with `result`: `{:ok, layouts}`, or `{:exit, reason}` for a crash."
  @spec drawn(t(), non_neg_integer(), {:ok, list()} | {:exit, term()}) :: t()
  def drawn(drawings, key, {:ok, layouts}),
    do: %{drawings | drawing: nil, drawn: Map.put(drawings.drawn, key, layouts)}

  def drawn(drawings, key, {:exit, _reason}),
    do: %{drawings | drawing: nil, crashed: MapSet.put(drawings.crashed, key)}

  # The key of the drawings of `graph`: the same graph, with the same Cards, heights and edges, has one.
  defp layout_key(graph),
    do:
      :erlang.phash2(
        {graph.order, graph.edges,
         Enum.map(graph.order, &LaneComponents.graph_card_height(graph.nodes[&1]))}
      )
end
