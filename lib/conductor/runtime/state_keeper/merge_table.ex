defmodule Conductor.Runtime.StateKeeper.MergeTable do
  @moduledoc """
  The helper of the StateKeeper that reads and writes the `merge_times` table, the merge history of the Cards
  (conductor#94; `Conductor.Runtime.Storage.MergeTime`). Only `StateKeeper.PerformanceRecorder` calls it, so the
  StateKeeper stays the one owner of the table (guides/architecture/boundary.md, rule 11).

  At each Clock Fact, `update/2` writes what changed of each Card that the StateKeeper holds, at the time of that
  Clock Fact: a Card in Build or Review gets its open row, its CI turns green in Review or stops being green, or its pull
  request merges. A Card that leaves Build and Review with no merge loses its open row, and so does a Card that the
  StateKeeper no longer holds. A merge deletes the older merges of its kind (reversible or irreversible) beyond the
  newest 100. It gives the green time of each Card in Review from the table, so a restart keeps it.

  No function raises (`StateKeeper.Safely`): a failed read or write gives `:error` and one error line in the log, and
  the next Clock Fact tries again.
  """

  import Ecto.Query, only: [from: 2]

  alias Conductor.Core.Facts.Card
  alias Conductor.Runtime.StateKeeper.Safely
  alias Conductor.Runtime.Storage.MergeTime
  alias Conductor.Runtime.Storage.Repo
  alias Ecto.Changeset

  # The merges of each kind that the table keeps, and that the merge budget reads.
  @keep 100

  @doc """
  Writes the changes of the merge history of `cards`, the StateKeeper's Cards, at `now`, and gives the green time of
  each Card in Review with green CI; `:error` when a read or write fails.
  """
  @spec update(map(), DateTime.t()) :: {:ok, %{String.t() => DateTime.t()}} | :error
  def update(cards, now) do
    Safely.run("record the merge history", fn ->
      open =
        Map.new(Repo.all(from(row in MergeTime, where: is_nil(row.merged_at))), &{&1.card, &1})

      for {card, row} <- open, cards[card] == nil, do: Repo.delete!(row)

      rows =
        for {card, entry} <- cards,
            row = change(open[card], card, entry, DateTime.truncate(now, :second)),
            do: row

      for %MergeTime{green_at: %DateTime{} = at} = row <- rows, into: %{}, do: {row.card, at}
    end)
  end

  @doc """
  The seconds from green CI to merge of the newest #{@keep} merges of reversible pull requests, the newest first, for
  the merge budget (`Conductor.Core.Stops.merge_budget/1`).
  """
  @spec waits() :: {:ok, [non_neg_integer()]} | :error
  def waits do
    Safely.run("read the merge times", fn ->
      from(row in MergeTime,
        where: row.reversible and not is_nil(row.merged_at) and not is_nil(row.green_at),
        order_by: [desc: row.merged_at, desc: row.id],
        limit: @keep,
        select: {row.green_at, row.merged_at}
      )
      |> Repo.all()
      |> Enum.map(fn {green_at, merged_at} -> max(DateTime.diff(merged_at, green_at), 0) end)
    end)
  end

  @doc """
  Marks the newest merge as one whose Deploy failed (conductor#213): the Deploy that follows a merge deploys it, so a
  failed Deploy is the one of the newest merge. `:ok`, or `:error` when the write fails.
  """
  @spec mark_deploy_failed() :: :ok | :error
  def mark_deploy_failed do
    newest =
      from(row in MergeTime,
        where: not is_nil(row.merged_at),
        order_by: [desc: row.merged_at, desc: row.id],
        limit: 1
      )

    Safely.run("mark the failed Deploy", fn ->
      if row = Repo.one(newest), do: Repo.update!(Changeset.change(row, deploy_failed: true))
    end)
    |> case do
      {:ok, _row} -> :ok
      :error -> :error
    end
  end

  @doc "The merges whose time falls in `from` (included) to `to` (excluded), the oldest first."
  @spec merged_between(DateTime.t(), DateTime.t()) :: {:ok, [MergeTime.t()]} | :error
  def merged_between(from, to) do
    Safely.run("read the merges", fn ->
      Repo.all(
        from(row in MergeTime,
          where: row.merged_at >= ^from and row.merged_at < ^to,
          order_by: [row.merged_at, row.id]
        )
      )
    end)
  end

  @doc "Every merge that the table keeps, with its title and time, for the reverts and fixes that follow a merge."
  @spec merges() :: {:ok, [%{title: String.t() | nil, merged_at: DateTime.t()}]} | :error
  def merges do
    Safely.run("read the merges", fn ->
      Repo.all(
        from(row in MergeTime,
          where: not is_nil(row.merged_at),
          select: map(row, [:title, :merged_at])
        )
      )
    end)
  end

  # The open row of a Card at `now`: none, a new one, a change, a merge or a delete. It gives the open row as it
  # stands, or nil for none.
  defp change(nil, card, %{facts: facts, walk: walk}, now) do
    if working?(walk) and not merged?(facts),
      do:
        Repo.insert!(%MergeTime{
          card: card,
          build_at: now,
          green_at: green(facts, walk, now, nil)
        })
  end

  defp change(row, _card, %{facts: facts, walk: walk}, now) do
    cond do
      merged?(facts) -> merge!(row, facts, now)
      not working?(walk) -> Repo.delete!(row) && nil
      true -> green!(row, green(facts, walk, now, row.green_at))
    end
  end

  defp green!(%{green_at: green_at} = row, green_at), do: row
  defp green!(row, green_at), do: Repo.update!(Changeset.change(row, green_at: green_at))

  # Records the merge of `row` at `now`, then deletes the older merges of its kind beyond the newest 100.
  defp merge!(row, facts, now) do
    reversible = not irreversible?(facts)
    title = Map.get(pull(facts), :title)
    Repo.update!(Changeset.change(row, merged_at: now, title: title, reversible: reversible))

    # The kind holds at most 101 merges here, so its ids are read whole.
    oldest =
      from(row in MergeTime,
        where: row.reversible == ^reversible and not is_nil(row.merged_at),
        order_by: [desc: row.merged_at, desc: row.id],
        select: row.id
      )
      |> Repo.all()
      |> Enum.drop(@keep)

    Repo.delete_all(from(row in MergeTime, where: row.id in ^oldest))
    nil
  end

  # The green time of a Card: kept while its CI stays green in Review, `now` when it turns green, nil when it is not.
  defp green(facts, walk, now, green_at) do
    green? = match?(%{stage: :review}, walk) and Map.get(pull(facts), :ci) == "success"
    if green?, do: green_at || now
  end

  defp working?(walk), do: match?(%{stage: stage} when stage in [:build, :review], walk)
  defp merged?(facts), do: Map.get(pull(facts), :merged) == true

  # The `PullRequest` Fact of a Card, or no field for a Card with none.
  defp pull(facts), do: Map.get(facts, :pull_request) || %{}

  # A Card with no Card Fact yet counts as reversible.
  defp irreversible?(facts),
    do: match?(%{card: %Card{}}, facts) and Card.irreversible?(facts.card.labels)
end
