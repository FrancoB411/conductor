defmodule Conductor.Runtime.StateKeeper.RefactorTable do
  @moduledoc """
  The helper of the StateKeeper that reads and writes the `review_scores` and `refactor_lists` tables (conductor#210;
  `Conductor.Core.RefactorList`), for `StateKeeper.ScoreRecorder`. Only the ScoreRecorder calls it, so the StateKeeper
  stays the one owner of the tables (guides/architecture/boundary.md, rule 11).

  No function raises (`StateKeeper.Safely`): a failed read or write gives `:error` and one error line in the log, and
  the next `Clock` Fact tries again.
  """

  import Ecto.Query, only: [from: 2]

  alias Conductor.Core.RefactorList
  alias Conductor.Runtime.StateKeeper.Safely
  alias Conductor.Runtime.Storage.RefactorList, as: SavedList
  alias Conductor.Runtime.Storage.Repo
  alias Conductor.Runtime.Storage.ReviewScore

  # The days that the `review_scores` table keeps a row, and the lists that the `refactor_lists` table keeps.
  @keep_days 56
  @keep_lists 12

  @doc "Records each Score row of `rows` at `now`, once for each Card, commit and round."
  @spec record([RefactorList.row()], DateTime.t()) :: :ok | :error
  def record([], _now), do: :ok

  def record(rows, now) do
    entries = for row <- rows, do: Map.put(row, :recorded_at, DateTime.truncate(now, :second))

    Safely.run("record the Score rows", fn ->
      Repo.insert_all(ReviewScore, entries,
        on_conflict: :nothing,
        conflict_target: [:card, :commit, :round]
      )
    end)
    |> done()
  end

  @doc """
  The weekly pass at `now`: when no list of the week before is saved, it saves the ranked Score rows of that week as
  its list, then deletes the Score rows older than #{@keep_days} days and each list but the #{@keep_lists} newest. While
  the list is saved, the pass reads one row by its key and writes nothing.
  """
  @spec weekly(DateTime.t()) :: :ok | :error
  def weekly(now) do
    %{week: week} = last_week = RefactorList.last_week(now)

    Safely.run("save the refactor list of #{week}", fn ->
      if Repo.get(SavedList, week) == nil, do: save(last_week, now)
    end)
    |> done()
  end

  defp save(%{week: week, from: from, to: to}, now) do
    rows =
      Repo.all(
        from(row in ReviewScore,
          where: row.recorded_at >= ^from and row.recorded_at < ^to,
          select: map(row, [:card, :commit, :round, :score, :reason, :files])
        )
      )

    list = %SavedList{
      week: week,
      items: RefactorList.rank(rows),
      saved_at: DateTime.truncate(now, :second)
    }

    Repo.transaction(fn ->
      Repo.insert!(list, on_conflict: :nothing)
      remove(now)
    end)
  end

  # The removers of both tables (guides/architecture/capacity.md, rule 2).
  defp remove(now) do
    oldest = DateTime.add(now, -@keep_days, :day)
    Repo.delete_all(from(row in ReviewScore, where: row.recorded_at < ^oldest))

    kept =
      from(list in SavedList, order_by: [desc: list.week], limit: @keep_lists, select: list.week)

    Repo.delete_all(from(list in SavedList, where: list.week not in subquery(kept)))
  end

  @doc "The newest saved list: its week and its rows; no week and no rows before the first weekly pass."
  @spec newest() :: {:ok, %{week: String.t() | nil, items: [map()]}} | :error
  def newest do
    Safely.run("read the refactor list", fn ->
      case Repo.one(from(list in SavedList, order_by: [desc: list.week], limit: 1)) do
        nil -> %{week: nil, items: []}
        %SavedList{week: week, items: items} -> %{week: week, items: items}
      end
    end)
  end

  defp done({:ok, _result}), do: :ok
  defp done(:error), do: :error
end
