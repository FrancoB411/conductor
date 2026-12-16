defmodule ConductorWeb.MilestoneGraph do
  @moduledoc """
  The milestone graph of the dependency tray (conductor#476), in the words of `ConductorWeb.LaneComponents.milestone_graph/1`:
  every Card of the picked Card's milestone, open and closed, each open Card outside the milestone that one of them
  waits on, an edge for each dependency, and the edges that end each chain in the milestone node.

  The milestone is the Epic, and no Epic Card exists (docs/decisions/20261212224205-the-milestone-is-the-epic.md): the
  graph's one final node is the milestone, `:milestone`, never a Card. An edge `{card, :milestone}` leaves each Card of
  the milestone that no Card of the milestone waits on, so every Card has a path to the milestone node. A Card outside
  the milestone gets no such edge: it reaches the milestone through the Card that waits on it.
  """

  @typedoc """
  What the graph needs besides the milestone's Cards: the picked Card, the milestone of the tray, the pill of each
  running Card, the function that writes a Card's number, the pills of a Draft and of a done Card, and the title and
  the milestone's title of each open Card outside the milestone that one of its Cards waits on.
  """
  @type context :: %{
          picked: String.t(),
          milestone: map(),
          running: %{String.t() => {String.t(), atom()}},
          number: (String.t() -> String.t()),
          draft: {String.t(), atom()},
          done: {String.t(), atom()},
          other_blockers: %{String.t() => %{title: String.t(), milestone: String.t() | nil}}
        }

  @doc """
  Each Card of the graph of `held`, the Cards of one milestone (the `Dependencies` Fact's `members`): the milestone's
  own Cards and the Cards outside it that they wait on.
  """
  @spec cards(map()) :: [String.t()]
  def cards(held),
    do: Enum.uniq(Map.keys(held) ++ for({_card, entry} <- held, on <- entry.blockers, do: on))

  @doc """
  The graph of `held`, the Cards of one milestone, each with its title, whether it is open and the Cards it waits on:
  `milestone`, the milestone node; `order`, the Cards outside the milestone and then its own Cards, each by its repo
  and number; `nodes`, the node of each Card; and `edges`.
  """
  @spec of(map(), context()) :: map()
  def of(held, context) do
    cards = sort(Map.keys(held))
    outside = sort(cards(held) -- cards)

    %{
      milestone: context.milestone,
      order: outside ++ cards,
      nodes:
        Map.new(cards, &{&1, own_node(&1, held[&1], context)})
        |> Map.merge(Map.new(outside, &{&1, outside_node(&1, context)})),
      edges: edges(held, cards)
    }
  end

  # An edge from each Card waited on to each Card that waits, then one from each end of a chain to the milestone node.
  defp edges(held, cards) do
    waited_on = MapSet.new(for card <- cards, on <- held[card].blockers, do: on)

    for(card <- cards, on <- sort(held[card].blockers), do: {on, card}) ++
      for card <- cards, not MapSet.member?(waited_on, card), do: {card, :milestone}
  end

  # A Card of the milestone: a closed Card is done, a running Card shows the pill of its Lane, any other is a Draft.
  defp own_node(card, entry, context),
    do: %{
      id: card,
      number: context.number.(card),
      title: entry.title,
      pill: pill(card, entry.open, context),
      done: not entry.open,
      picked: card == context.picked,
      other: nil
    }

  # An open Card outside the milestone that a Card of it waits on: it names its own milestone.
  defp outside_node(card, context) do
    other = Map.get(context.other_blockers, card, %{title: card, milestone: nil})

    %{
      id: card,
      number: context.number.(card),
      title: other.title,
      pill: pill(card, true, context),
      done: false,
      picked: card == context.picked,
      other: other.milestone || "No milestone"
    }
  end

  defp pill(_card, false, context), do: context.done
  defp pill(card, true, context), do: context.running[card] || context.draft

  # Cards by their repo and their number.
  defp sort(cards) do
    Enum.sort_by(cards, fn card ->
      [repo, number] = String.split(card, "#", parts: 2)
      {repo, String.to_integer(number)}
    end)
  end
end
