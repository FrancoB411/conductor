defmodule Conductor.Runtime.StateKeeper.RoadmapRecorder do
  @moduledoc """
  The helper of the StateKeeper that reads the roadmap graph, for the Progress page (conductor#182). Only
  `StateKeeper.PerformanceRecorder` calls it. It reads no table: the graph comes from the newest `Dependencies` Fact.

  - `roadmap/1`: the roadmap graph of the newest `Dependencies` Fact (`Conductor.Core.Roadmap.groups/1`), and for each
    open Card on the Board, in any repo, its milestone and its neighbours (`Conductor.Core.Roadmap.neighbours/2`), for
    the dependency tray (conductor#427, conductor#465). Its `read?` says whether a read came (conductor#745).
  """

  alias Conductor.Core.OwnerTime
  alias Conductor.Core.Roadmap
  alias Conductor.Core.Stops

  @doc """
  The roadmap graph of `dependencies`, the newest `Dependencies` Fact or nil: the title of each open Card, the open
  Cards by how many open Cards each waits on (`Conductor.Core.Roadmap.groups/1`), and the pill of a Card that no
  Engineer works on yet.

  For the dependency tray (conductor#465) it gives `cards`: for each open Card on the Board or in the roadmap
  milestone, in any repo, the key of its milestone (nil for none), the open Cards it waits on and the open Cards that
  wait on it (`Conductor.Core.Roadmap.neighbours/2`); `milestones`, each of their milestones by its key; and `names`,
  the title of each of these Cards and of each open Card that one of them waits on.

  For the milestone graphs of the Milestones panel (conductor#476, conductor#485) it gives `graphs`, every Card of each
  open milestone and of each milestone that holds an open Card of the Board, by the milestone's key, and `other_blockers`, each open Card outside such a milestone that one of
  its Cards waits on (the `Dependencies` Fact's `members` and `other_blockers`), with the pill of a closed Card. Each
  closed milestone of `milestones` keeps `closed_on`, the date of its close in the Owner's day, for the Shipped panel
  (conductor#499).

  `read?` is false while the milestones are unknown: the config names a roadmap, and no `Dependencies` Fact came since
  the start. With no roadmap in the config no read ever comes, so `read?` is true (conductor#745).
  """
  @spec roadmap(map() | nil) :: map()
  def roadmap(nil),
    do: %{
      read?: Application.get_env(:conductor, :roadmap) == nil,
      titles: %{},
      ready: [],
      one: [],
      more: [],
      cards: %{},
      milestones: %{},
      names: %{},
      graphs: %{},
      other_blockers: %{},
      draft: draft(),
      done: Stops.pill(:done)
    }

  def roadmap(dependencies) do
    dependencies
    |> Roadmap.groups()
    |> Map.merge(%{
      read?: true,
      titles: titles(dependencies.cards),
      cards: links(dependencies.board),
      milestones: Map.new(dependencies.milestones, &with_closed_on/1),
      names: Map.merge(dependencies.off_board, titles(dependencies.board)),
      graphs: dependencies.members,
      other_blockers: dependencies.other_blockers,
      draft: draft(),
      done: Stops.pill(:done)
    })
  end

  defp with_closed_on({title, %{closed_at: %DateTime{} = at} = milestone}),
    do: {title, Map.put(milestone, :closed_on, OwnerTime.today(at))}

  defp with_closed_on(open), do: open

  defp titles(cards), do: Map.new(cards, fn {card, %{title: title}} -> {card, title} end)

  # For each Card of `board`, the key of its milestone and its neighbours over the edges of every Card of `board`.
  defp links(board) do
    edges = for {to, %{blockers: blockers}} <- board, from <- Enum.uniq(blockers), do: {from, to}

    Map.new(board, fn {card, %{milestone: milestone}} ->
      {card, Map.put(Roadmap.neighbours(card, edges), :milestone, milestone)}
    end)
  end

  # The pill of an open Card that no Engineer works on yet.
  defp draft, do: Stops.pill(:draft)
end
