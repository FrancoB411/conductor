defmodule Conductor.Core.Roadmap do
  @moduledoc """
  Calculates the roadmap graph of the open Cards from their dependencies, and writes it as the text of
  `ROADMAP-GRAPH.md` (conductor#73). It is a pure function on a plain map of edges, not `:digraph`, which keeps its
  graph in ETS tables (guides/architecture/modules.md, section 5).

  The input names each open Card with its title and the Cards it waits on (its blockers). A blocker that is not an open
  Card of the input, such as a closed Card, has no node and its edge goes.

  - **Layers:** a Card that waits on no open Card is in layer 0. A Card that waits on other Cards is one layer after
    the latest of them.
  - **Cycles:** Cards that wait on each other, through one or more arrows. A Card in a cycle, or one that waits on a
    Card in a cycle, gets no layer.
  - **The longest chain:** the Cards from layer 0 to the Card of the latest layer, each waiting on the one before.
  """

  alias Conductor.Core.Facts.Dependencies
  alias Conductor.Core.Fingerprinter

  @typedoc "An open Card: its title and the Cards it waits on."
  @type card :: %{title: String.t(), blockers: [String.t()]}

  @typedoc "The graph: its nodes, its arrows `{from, to}` (`to` waits on `from`), layers, cycles and longest chain."
  @type t :: %{
          titles: %{String.t() => String.t()},
          edges: [{String.t(), String.t()}],
          layers: [[String.t()]],
          cycles: [[String.t()]],
          unplaced: [String.t()],
          chain: [String.t()]
        }

  # The graph of the open Cards `cards`, each named `<repo>#<number>`.
  @spec graph(%{String.t() => card()}) :: t()
  defp graph(cards) do
    names = cards |> Map.keys() |> sort()
    edges = edges(cards, names)
    waits_on = Map.new(names, fn card -> {card, for({from, ^card} <- edges, do: from)} end)
    layer_of = layers(waits_on, %{})
    {placed, unplaced} = Enum.split_with(names, &Map.has_key?(layer_of, &1))

    %{
      titles: Map.new(cards, fn {card, %{title: title}} -> {card, title} end),
      edges: edges,
      layers: by_layer(placed, layer_of),
      cycles: cycles(unplaced, edges),
      unplaced: unplaced,
      chain: chain(placed, layer_of, waits_on)
    }
  end

  @doc """
  The open Cards of `dependencies` by how many open Cards each waits on, for the roadmap graph of the Progress page
  (conductor#182): `ready`, the Cards that wait on no open Card and can go into Build now (layer 0), `one`, the Cards
  that wait on one, and `more`, the Cards that wait on two or more. Each list sorts by repo, then by number.

      iex> cards = %{
      ...>   "conductor#1" => %{title: "A", blockers: []},
      ...>   "conductor#2" => %{title: "B", blockers: ["conductor#1", "conductor#9"]},
      ...>   "conductor#3" => %{title: "C", blockers: ["conductor#1", "conductor#2"]}
      ...> }
      iex> Conductor.Core.Roadmap.groups(%Conductor.Core.Facts.Dependencies{cards: cards, milestone: nil})
      %{ready: ["conductor#1"], one: ["conductor#2"], more: ["conductor#3"]}
  """
  @spec groups(Dependencies.t()) :: %{ready: [String.t()], one: [String.t()], more: [String.t()]}
  def groups(%Dependencies{cards: cards}) do
    %{edges: edges, titles: titles} = graph(cards)
    groups = titles |> Map.keys() |> sort() |> Enum.group_by(&group(&1, edges))
    %{ready: groups[:ready] || [], one: groups[:one] || [], more: groups[:more] || []}
  end

  @doc """
  The arrows `{from, to}` of the open Cards of `dependencies`: `to` waits on `from`. A blocker that is not an open Card
  of the milestone has no arrow. The arrows sort by the Card that waits, then by the Card it waits on.

      iex> cards = %{
      ...>   "conductor#1" => %{title: "A", blockers: []},
      ...>   "conductor#2" => %{title: "B", blockers: ["conductor#1", "conductor#9"]}
      ...> }
      iex> Conductor.Core.Roadmap.edges(%Conductor.Core.Facts.Dependencies{cards: cards, milestone: nil})
      [{"conductor#1", "conductor#2"}]
  """
  @spec edges(Dependencies.t()) :: [{String.t(), String.t()}]
  def edges(%Dependencies{cards: cards}), do: edges(cards, cards |> Map.keys() |> sort())

  @doc """
  The neighbours of `card` in the graph of `edges`, for the dependency tray of the Progress page (conductor#427): the
  Cards it waits on and the Cards that wait on it, each list sorted by repo, then by number. It is a pure function: the
  same Card and edges always give the same two lists.

      iex> edges = [{"conductor#430", "conductor#431"}, {"conductor#430", "conductor#432"}, {"conductor#431", "conductor#433"}]
      iex> Conductor.Core.Roadmap.neighbours("conductor#431", edges)
      %{waits_on: ["conductor#430"], waited_by: ["conductor#433"]}
  """
  @spec neighbours(String.t(), [{String.t(), String.t()}]) :: %{
          waits_on: [String.t()],
          waited_by: [String.t()]
        }
  def neighbours(card, edges),
    do: %{
      waits_on: sort(Enum.uniq(for {from, ^card} <- edges, do: from)),
      waited_by: sort(Enum.uniq(for {^card, to} <- edges, do: to))
    }

  # The group of `card` by the count of the arrows into it: the open Cards it waits on.
  defp group(card, edges) do
    case Enum.count(edges, fn {_from, to} -> to == card end) do
      0 -> :ready
      1 -> :one
      _more -> :more
    end
  end

  @doc """
  The text of the graph of `dependencies`, and the key of its redraw: `{text, fingerprint}`, or `:drawn` when the file
  on its branch holds that text already. The fingerprint is the hash of the text and of the commit that last changed
  the file on its branch, so each write of the file gives the next redraw a new key.
  """
  @spec redraw(Dependencies.t()) :: {String.t(), String.t()} | :drawn
  def redraw(%Dependencies{cards: cards, drawn: drawn, commit: commit} = dependencies) do
    case cards |> graph() |> render(dependencies) do
      ^drawn -> :drawn
      text -> {text, Fingerprinter.hash([text, commit])}
    end
  end

  # The arrows `{from, to}`: `to` waits on `from`. A blocker that is not an open Card has no arrow.
  defp edges(cards, names),
    do:
      for(
        to <- names,
        from <- Enum.uniq(cards[to].blockers),
        Map.has_key?(cards, from),
        do: {from, to}
      )

  defp by_layer(placed, layer_of),
    do: placed |> Enum.group_by(&layer_of[&1]) |> Enum.sort() |> Enum.map(&elem(&1, 1))

  # The layer of each Card that waits on no Card of a cycle: one pass places each Card whose blockers all have a layer,
  # until a pass places none.
  defp layers(waits_on, layer_of) do
    new =
      for {card, blockers} <- waits_on,
          not Map.has_key?(layer_of, card),
          Enum.all?(blockers, &Map.has_key?(layer_of, &1)),
          into: %{},
          do: {card, blockers |> Enum.map(&(layer_of[&1] + 1)) |> Enum.max(fn -> 0 end)}

    if new == %{}, do: layer_of, else: layers(waits_on, Map.merge(layer_of, new))
  end

  # The cycles among the Cards with no layer: each group of Cards that reach each other through the arrows, and a Card
  # that waits on itself. A Card that only waits on a cycle is in none.
  defp cycles(unplaced, edges) do
    reach = Map.new(unplaced, &{&1, reach([&1], edges, MapSet.new())})

    unplaced
    |> Enum.map(fn card -> Enum.filter(unplaced, &(&1 in reach[card] and card in reach[&1])) end)
    |> Enum.reject(&(&1 == []))
    |> Enum.uniq()
  end

  # The Cards that wait, through one or more arrows, on a Card of `cards`.
  defp reach([], _edges, seen), do: seen

  defp reach(cards, edges, seen) do
    next = for {from, to} <- edges, from in cards, to not in seen, uniq: true, do: to
    reach(next, edges, MapSet.union(seen, MapSet.new(next)))
  end

  # The longest chain: from the first Card of the latest layer back to layer 0, through the first blocker one layer
  # before it each time.
  defp chain([], _layer_of, _waits_on), do: []

  defp chain(placed, layer_of, waits_on) do
    last = Enum.max_by(placed, &layer_of[&1], fn -> nil end)
    back(last, layer_of, waits_on, [last])
  end

  defp back(card, layer_of, waits_on, chain) do
    case waits_on[card] |> sort() |> Enum.find(&(layer_of[&1] == layer_of[card] - 1)) do
      nil -> chain
      blocker -> back(blocker, layer_of, waits_on, [blocker | chain])
    end
  end

  # The text of `ROADMAP-GRAPH.md` for `graph`: the count of the milestone first.
  @spec render(t(), Dependencies.t()) :: String.t()
  defp render(graph, dependencies) do
    count(dependencies.milestone) <>
      """
      <!-- Conductor draws this file (conductor#73). Do not edit it: Conductor draws it again when a dependency changes or a Card closes. -->

      # Roadmap Graph

      Conductor draws this graph from the dependencies of the open Cards of the milestone in the GitHost.
      An arrow `A --> B` means that B waits on A. A closed Card has no node, and a Card outside the milestone has none.
      Layer 0 holds the Cards that wait on no open Card: they can go into Build now. A thick border marks them.
      A Card of a later layer waits on a Card of the layer before it.

      ```mermaid
      flowchart LR
      #{mermaid(graph)}```

      ## Waits on Cards outside the milestone

      #{outside_text(dependencies)}
      #{Enum.map_join(Enum.with_index(graph.layers), &layer(graph, &1))}
      ## The longest chain

      #{chain_text(graph.chain)}

      ## Cycles

      #{cycles_text(graph)}
      """
  end

  # The first line of the graph counts the milestone, so the graph is the burn-down (conductor#302).
  defp count(%{title: title, open: open, closed: closed}),
    do: "#{title}: #{closed} of #{open + closed} closed, #{open} open.\n\n"

  # Each open Card outside the milestone that a Card of the graph waits on, with the Cards that wait on it.
  defp outside_text(%Dependencies{outside: outside}) when outside == %{}, do: "None.\n"

  defp outside_text(%Dependencies{outside: outside, cards: cards}) do
    for {card, title} <- Enum.sort_by(outside, fn {card, _title} -> key(card) end), into: "" do
      case cards |> Map.keys() |> Enum.filter(&(card in cards[&1].blockers)) |> sort() do
        [one] -> "- #{card}: #{title}, which #{one} waits on.\n"
        many -> "- #{card}: #{title}, which #{Enum.join(many, ", ")} wait on.\n"
      end
    end
  end

  defp mermaid(graph) do
    nodes =
      for {card, title} <- sort_titles(graph),
          do: ~s(  #{node_id(card)}["#{label(card, title)}"]\n)

    arrows = for {from, to} <- graph.edges, do: "  #{node_id(from)} --> #{node_id(to)}\n"

    ready =
      case graph.layers do
        [first | _] ->
          "  classDef ready stroke-width:4px\n  class #{Enum.map_join(first, ",", &node_id/1)} ready\n"

        [] ->
          ""
      end

    Enum.join(nodes ++ arrows) <> ready
  end

  defp layer(graph, {cards, number}),
    do: "\n## Layer #{number}\n\n" <> Enum.map_join(cards, &"- #{&1}: #{graph.titles[&1]}\n")

  defp chain_text([]), do: "No open Card."
  defp chain_text([_one]), do: "No Card waits on another."
  defp chain_text(chain), do: Enum.join(chain, " --> ") <> " (#{length(chain)} Cards)"

  defp cycles_text(%{cycles: [], unplaced: []}), do: "None."

  defp cycles_text(graph) do
    in_cycle = List.flatten(graph.cycles)

    lines =
      Enum.map(graph.cycles, &cycle_line/1) ++
        for card <- graph.unplaced, card not in in_cycle, do: "- #{card} waits on a cycle."

    Enum.join(["These Cards get no layer until the cycle ends.", "" | lines], "\n")
  end

  defp cycle_line([card]), do: "- #{card} waits on itself."

  defp cycle_line(cards),
    do: "- #{Enum.join(Enum.drop(cards, -1), ", ")} and #{List.last(cards)} wait on each other."

  defp sort_titles(graph), do: Enum.sort_by(graph.titles, fn {card, _title} -> key(card) end)

  # A mermaid node id: the Card's name with each sign that is not a letter or a digit changed to `_`.
  defp node_id(card), do: String.replace(card, ~r/[^A-Za-z0-9]/, "_")

  # A mermaid label holds no double quote: mermaid writes it as `#quot;`.
  defp label(card, title), do: String.replace("#{card}: #{title}", ~s("), "#quot;")

  defp sort(cards), do: Enum.sort_by(cards, &key/1)

  # Cards sort by repo, then by number as a number, so conductor#9 comes before conductor#10. Each Card's name holds
  # a `#`: the GitHost names it `<repo>#<number>`.
  defp key(card) do
    [repo, number] = String.split(card, "#", parts: 2)
    {repo, String.to_integer(number)}
  end
end
