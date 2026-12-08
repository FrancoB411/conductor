defmodule Conductor.Runtime.StateKeeper.BurnDownTable do
  @moduledoc """
  The helper of the StateKeeper that reads and writes the `burn_downs` table (conductor#182;
  `Conductor.Runtime.Storage.BurnDown`). Only the StateKeeper calls it, so the StateKeeper stays the one owner of the
  table (guides/architecture/boundary.md, rule 11).

  No function raises (`StateKeeper.Safely`): a failed read or write gives `:error` and one error line in the log, and
  the next Clock Fact tries the save again.
  """

  import Ecto.Query, only: [from: 2]

  alias Conductor.Core.BurnDown
  alias Conductor.Runtime.StateKeeper.Safely
  alias Conductor.Runtime.Storage.BurnDown, as: Row
  alias Conductor.Runtime.Storage.Repo

  @doc """
  Saves `row` (`Conductor.Core.BurnDown.row/2`) at `now`, once: a day with a saved row keeps it. Then deletes the rows
  older than `Conductor.Core.BurnDown.oldest_kept/1` of its day, so the table holds 30 rows or fewer.
  """
  @spec save(BurnDown.row(), DateTime.t()) :: :ok | :error
  def save(row, now) do
    oldest = BurnDown.oldest_kept(row.day)
    fields = Map.put(row, :saved_at, DateTime.truncate(now, :second))

    "save the burn-down of #{row.day}"
    |> Safely.run(fn ->
      Repo.transaction(fn ->
        Repo.insert_all(Row, [fields], on_conflict: :nothing, conflict_target: [:day])
        Repo.delete_all(from(saved in Row, where: saved.day < ^oldest))
      end)
    end)
    |> case do
      {:ok, _result} -> :ok
      :error -> :error
    end
  end

  @doc "Each saved day of the burn-down, the oldest first; `:error` when the read fails."
  @spec all() :: {:ok, [BurnDown.row()]} | :error
  def all,
    do:
      Safely.run("read the burn-down", fn ->
        Repo.all(
          from(saved in Row,
            order_by: saved.day,
            select: %{day: saved.day, total: saved.total, closed: saved.closed, open: saved.open}
          )
        )
      end)
end
