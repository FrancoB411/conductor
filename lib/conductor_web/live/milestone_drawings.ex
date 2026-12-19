defmodule ConductorWeb.MilestoneDrawings do
  @moduledoc """
  The drawings of the milestone graphs of the Progress page (conductor#603): which graphs the page drew, which it draws
  now in the background, and which drawers the Owner opened. A load draws no graph; the page draws the graph of a
  drawer when the Owner opens it, and the graph of the tray's milestone, whose link opens its drawer. Each drawing is
  the four layouts of `ConductorWeb.LaneComponents.graph_layouts/1`, kept by `layout_key/1`, so a graph that stays the
  same keeps its drawing from one load to the next.
  """

  alias ConductorWeb.LaneComponents

  @typedoc "The drawings by `layout_key/1`, the keys that a task draws now, and the ids of the open drawers."
  @type t :: %{drawn: %{non_neg_integer() => list()}, drawing: MapSet.t(), opened: MapSet.t()}

  @doc "No drawing yet, and no open drawer."
  @spec new() :: t()
  def new, do: %{drawn: %{}, drawing: MapSet.new(), opened: MapSet.new()}

  @doc "The Owner opened the drawer `id`."
  @spec open(t(), String.t()) :: t()
  def open(drawings, id), do: %{drawings | opened: MapSet.put(drawings.opened, id)}

  @doc "The Owner closed the drawer `id`: its graph needs no drawing after the next load."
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

  @doc "`drawings` with only the drawings of the graphs of `data`, the data of a new load."
  @spec keep(t(), map()) :: t()
  def keep(drawings, data),
    do: %{drawings | drawn: Map.take(drawings.drawn, Enum.map(rows(data), &layout_key(&1.graph)))}

  @doc """
  The rows of `data` whose graph the page shows with no click and has no drawing yet, and that no task draws now: each
  open drawer, and the drawer `tray` of the tray's milestone. Gives them, their keys, and `drawings` with those keys as
  drawn now.
  """
  @spec next(t(), map(), String.t() | nil) :: {[map()], [non_neg_integer()], t()}
  def next(drawings, data, tray) do
    ids = MapSet.put(drawings.opened, tray)

    rows =
      rows(data)
      |> Enum.filter(&(&1.id in ids and &1[:layouts] == :pending))
      |> Enum.reject(&MapSet.member?(drawings.drawing, layout_key(&1.graph)))
      |> Enum.uniq_by(&layout_key(&1.graph))

    keys = Enum.map(rows, &layout_key(&1.graph))
    {rows, keys, %{drawings | drawing: MapSet.union(drawings.drawing, MapSet.new(keys))}}
  end

  @doc "The task that drew `keys` ended with `result`: `{:ok, drawings}`, or `{:exit, reason}` for a crashed task."
  @spec drawn(t(), [non_neg_integer()], {:ok, map()} | {:exit, term()}) :: t()
  def drawn(drawings, keys, result) do
    new =
      case result do
        {:ok, layouts} -> layouts
        {:exit, _reason} -> %{}
      end

    %{
      drawings
      | drawn: Map.merge(drawings.drawn, new),
        drawing: MapSet.difference(drawings.drawing, MapSet.new(keys))
    }
  end

  @doc """
  The four drawings of the graph of each of `rows`, by `layout_key/1`: all graphs at the same time, one task for each.
  The page runs it in the background.
  """
  @spec draw([map()]) :: %{non_neg_integer() => list()}
  def draw(rows) do
    rows
    |> Task.async_stream(&{layout_key(&1.graph), LaneComponents.graph_layouts(&1.graph)},
      timeout: :infinity,
      ordered: false
    )
    |> Map.new(fn {:ok, pair} -> pair end)
  end

  # The key of the drawings of `graph`: the same graph, with the same Cards, heights and edges, has one.
  defp layout_key(graph),
    do:
      :erlang.phash2(
        {graph.order, graph.edges,
         Enum.map(graph.order, &LaneComponents.graph_card_height(graph.nodes[&1]))}
      )

  defp rows(data), do: data.milestones ++ data.shipped
end
