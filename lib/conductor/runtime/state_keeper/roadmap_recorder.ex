defmodule Conductor.Runtime.StateKeeper.RoadmapRecorder do
  @moduledoc """
  The helper of the StateKeeper that reads the roadmap graph and records the daily burn-down of the roadmap milestone,
  for the Progress page (conductor#182). Only `StateKeeper.ProgressView` calls it, so the StateKeeper stays the one
  owner of the `burn_downs` table (guides/architecture/boundary.md, rule 11).

  - `roadmap/1`: the roadmap graph of the newest `Dependencies` Fact (`Conductor.Core.Roadmap.groups/1`), and for each
    open Card on the Board, in any repo, its milestone and its neighbours (`Conductor.Core.Roadmap.neighbours/2`), for
    the dependency tray (conductor#427, conductor#465).
  - `count/3` and `burn_down/0`: at the first Clock Fact of a day of the Owner's time zone that comes after a `Dependencies` Fact, it saves
    the row of the day (`Conductor.Core.BurnDown`) through `StateKeeper.BurnDownTable`, which also deletes the rows
    older than 30 days.
  """

  alias Conductor.Core.BurnDown
  alias Conductor.Core.Roadmap
  alias Conductor.Core.Stops
  alias Conductor.Runtime.StateKeeper.BurnDownTable

  @doc """
  The roadmap graph of `dependencies`, the newest `Dependencies` Fact or nil: the milestone with the link of its page
  (the GitHost Adapter gives it), the title of each open Card, the open Cards by how many open Cards each waits on
  (`Conductor.Core.Roadmap.groups/1`), and the pill of a Card that no Engineer works on yet.

  For the dependency tray (conductor#465) it gives `cards`: for each open Card on the Board or in the roadmap
  milestone, in any repo, the key of its milestone (nil for none), the open Cards it waits on and the open Cards that
  wait on it (`Conductor.Core.Roadmap.neighbours/2`); `milestones`, each of their milestones by its key; and `names`,
  the title of each of these Cards and of each open Card that one of them waits on.

  For the milestone graphs of the Milestones panel (conductor#476, conductor#485) it gives `graphs`, every Card of each
  open milestone and of each milestone that holds an open Card of the Board, by the milestone's key, and `other_blockers`, each open Card outside such a milestone that one of
  its Cards waits on (the `Dependencies` Fact's `members` and `other_blockers`), with the pill of a closed Card.
  """
  @spec roadmap(map() | nil) :: map()
  def roadmap(nil),
    do: %{
      milestone: nil,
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
      milestone: dependencies.milestone,
      titles: titles(dependencies.cards),
      cards: links(dependencies.board),
      milestones: dependencies.milestones,
      names: Map.merge(dependencies.off_board, titles(dependencies.board)),
      graphs: dependencies.members,
      other_blockers: dependencies.other_blockers,
      draft: draft(),
      done: Stops.pill(:done)
    })
  end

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

  @doc """
  Saves the row of the burn-down of the Owner's day of `now` from the milestone of `dependencies`, the newest
  `Dependencies` Fact, when that day has no count yet (`Conductor.Core.BurnDown.due?/2`). Gives the day of the last
  count that worked: `counted_on` when nothing was due, no Fact came yet, or the save failed, so the next Clock Fact
  tries again.
  """
  @spec count(Date.t() | nil, DateTime.t(), map() | nil) :: Date.t() | nil
  def count(counted_on, _now, nil), do: counted_on

  def count(counted_on, now, %{milestone: milestone}) do
    row = BurnDown.row(milestone, now)

    if BurnDown.due?(counted_on, now) and BurnDownTable.save(row, now) == :ok,
      do: row.day,
      else: counted_on
  end

  @doc "Each saved day of the burn-down, the oldest first (`StateKeeper.BurnDownTable.all/0`)."
  defdelegate burn_down(), to: BurnDownTable, as: :all
end
