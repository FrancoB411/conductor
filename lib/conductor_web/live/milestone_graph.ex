defmodule ConductorWeb.MilestoneGraph do
  @moduledoc """
  The dependency graph of one milestone drawer of the Milestones panel (conductor#485), in the words of
  `ConductorWeb.LaneComponents.milestone_graph/1`: every Card of the milestone, open and closed, in every repo, each
  open Card outside the milestone that one of them waits on, an edge for each dependency, and the edges that end each
  chain in the milestone node.

  The milestone is the Epic, and no Epic Card exists (docs/decisions/20261212224205-the-milestone-is-the-epic.md): the
  graph's one final node is the milestone, `:milestone`, never a Card. An edge `{card, :milestone}` leaves each Card of
  the milestone that no Card of the milestone waits on, so every Card has a path to the milestone node. A Card outside
  the milestone gets no such edge: it reaches the milestone through the Card that waits on it.

  Each node has a state: `:running` (an Engineer works on it, so it shows the pill of its Lane), `:pending` (open, in
  Build or Review on the Board, and no Engineer works on it, such as a Card that waits for a free Engineer,
  conductor#569), `:draft` (any other open Card that no Engineer works on), `:done` (closed) or `:other` (a Card of
  another milestone, or of none). A Card of another open
  milestone names it by its place in the panel, "Milestone N"; a Card of no milestone names none. A Card that two or
  more Cards of the milestone wait on says how many: it holds up the most work.
  """

  use Gettext, backend: ConductorWeb.Gettext

  # The columns of the Board whose open Cards wait for an Engineer, or for a review, with none at work.
  @pending_columns ["Build", "Review"]

  @typedoc """
  What the graph needs besides the milestone's Cards: the milestone node (its name and its link), the pill of each
  running Card, the function that writes a Card's number, the pills of a Draft and of a done Card, the title and the
  milestone's title of each open Card outside the milestone that one of its Cards waits on, and the place of each
  open milestone in the panel, by its title.
  """
  @type context :: %{
          milestone: map(),
          running: %{String.t() => {String.t(), atom()}},
          number: (String.t() -> String.t()),
          draft: {String.t(), atom()},
          done: {String.t(), atom()},
          other_blockers: %{String.t() => %{title: String.t(), milestone: String.t() | nil}},
          places: %{String.t() => pos_integer()}
        }

  # Each Card of the graph of `held`, the Cards of one milestone (the `Dependencies` Fact's `members`): the milestone's
  # own Cards and the Cards outside it that they wait on.
  defp cards(held),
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
    context = Map.put(context, :waiters, waiters(held, cards))

    %{
      milestone: context.milestone,
      order: outside ++ cards,
      nodes:
        Map.new(cards, &{&1, own_node(&1, held[&1], context)})
        |> Map.merge(Map.new(outside, &{&1, outside_node(&1, context)})),
      edges: edges(held, cards)
    }
  end

  # How many Cards of the milestone wait on each Card.
  defp waiters(held, cards),
    do:
      for(
        card <- cards,
        on <- Enum.uniq(held[card].blockers),
        reduce: %{},
        do: (acc -> Map.update(acc, on, 1, &(&1 + 1)))
      )

  # An edge from each Card waited on to each Card that waits, then one from each end of a chain to the milestone node.
  defp edges(held, cards) do
    waited_on = MapSet.new(for card <- cards, on <- held[card].blockers, do: on)

    for(card <- cards, on <- sort(held[card].blockers), do: {on, card}) ++
      for card <- cards, not MapSet.member?(waited_on, card), do: {card, :milestone}
  end

  # A Card of the milestone: a closed Card is done, a running Card shows the pill of its Lane, an open Card in Build or
  # Review is Pending, with its pill in the text color, and any other is a Draft.
  defp own_node(card, entry, context) do
    {state, pill} =
      cond do
        not entry.open -> {:done, context.done}
        context.running[card] -> {:running, context.running[card]}
        entry[:column] in @pending_columns -> {:pending, {gettext("Pending"), :open}}
        true -> {:draft, context.draft}
      end

    node(card, %{title: entry.title, state: state, pill: pill, other: nil}, context)
  end

  # An open Card outside the milestone that a Card of it waits on: it names its own milestone by its place in the
  # panel, or by its title when the panel holds no such milestone; a Card of no milestone names none.
  defp outside_node(card, context) do
    other = Map.get(context.other_blockers, card, %{title: card, milestone: nil})

    fields = %{
      title: other.title,
      state: :other,
      pill: context.running[card] || context.draft,
      other: label(other.milestone, context.places)
    }

    node(card, fields, context)
  end

  defp label(nil, _places), do: nil

  defp label(title, places) do
    case places[title] do
      nil -> title
      place -> gettext("Milestone %{place}", place: place)
    end
  end

  defp node(card, fields, context),
    do:
      Map.merge(fields, %{
        id: card,
        number: context.number.(card),
        why: why(Map.get(context.waiters, card, 0))
      })

  defp why(count) when count >= 2, do: gettext("%{count} Cards wait on it", count: count)
  defp why(_count), do: nil

  # Cards by their repo and their number.
  defp sort(cards) do
    Enum.sort_by(cards, fn card ->
      [repo, number] = String.split(card, "#", parts: 2)
      {repo, String.to_integer(number)}
    end)
  end
end
