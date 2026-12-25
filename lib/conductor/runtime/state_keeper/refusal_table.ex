defmodule Conductor.Runtime.StateKeeper.RefusalTable do
  @moduledoc """
  The helper of the StateKeeper that counts the refusals, and reads and writes the `refusals` table (conductor#761;
  `Conductor.Runtime.Storage.RefusalCount`). Only `StateKeeper.ScoreRecorder` calls it, so the StateKeeper stays the one
  owner of the table (guides/architecture/boundary.md, rule 11).

  The counts wait in memory for the next Clock Fact, so a hook waits for no write, and many refusals give one write.
  They hold one number for each hook, rule and Role, so they stay small when each write fails.

  No function raises (`StateKeeper.Safely`): a failed read or write gives one error line in the log. A failed write
  keeps the counts, and the next Clock Fact writes them again.
  """

  import Ecto.Query, only: [from: 2]

  alias Conductor.Runtime.StateKeeper.Safely
  alias Conductor.Runtime.Storage.RefusalCount
  alias Conductor.Runtime.Storage.Repo

  @typedoc "The counts that wait for the next Clock Fact, by hook, rule and Role."
  @type pending :: %{{String.t(), String.t(), String.t()} => pos_integer()}

  @typedoc "The count of one hook, rule and Role."
  @type line :: %{
          hook: String.t(),
          rule: String.t(),
          role: String.t(),
          count: pos_integer()
        }

  @doc "Adds one to the count of each rule of `rules`, which `hook` refused or warned a session of `role` with."
  @spec count(pending(), String.t(), [String.t()], atom()) :: pending()
  def count(pending, hook, rules, role) do
    for rule <- rules, reduce: pending do
      pending -> Map.update(pending, {hook, rule, Atom.to_string(role)}, 1, &(&1 + 1))
    end
  end

  @doc """
  Adds the counts `pending` to the rows of the day of `now`, in one write, and gives the counts that still wait: none,
  or all of them when the write fails.
  """
  @spec save(pending(), DateTime.t()) :: pending()
  def save(pending, _now) when pending == %{}, do: pending

  def save(pending, now) do
    day = DateTime.to_date(now)

    rows =
      for {{hook, rule, role}, count} <- pending,
          do: %{day: day, hook: hook, rule: rule, role: role, count: count}

    add =
      from(row in RefusalCount, update: [set: [count: row.count + fragment("excluded.count")]])

    result =
      Safely.run("save the counts of the refusals", fn ->
        Repo.insert_all(RefusalCount, rows,
          on_conflict: add,
          conflict_target: [:day, :hook, :rule, :role]
        )
      end)

    if result == :error, do: pending, else: %{}
  end

  @doc """
  The counts of the last `days` days in UTC at `now`, today included: the first day `from`, the last day `to`, and one
  line for each hook, rule and Role, the highest count first. `:error` when the read fails, or before the first Clock
  Fact (`now` nil).
  """
  @spec last(DateTime.t() | nil, pos_integer()) ::
          {:ok, %{from: Date.t(), to: Date.t(), refusals: [line()]}} | :error
  def last(nil, _days), do: :error

  def last(now, days) do
    today = DateTime.to_date(now)
    from = Date.add(today, 1 - days)

    lines =
      from(row in RefusalCount,
        where: row.day >= ^from,
        group_by: [row.hook, row.rule, row.role],
        order_by: [desc: sum(row.count), asc: row.hook, asc: row.rule, asc: row.role],
        select: %{hook: row.hook, rule: row.rule, role: row.role, count: sum(row.count)}
      )

    Safely.run("read the counts of the refusals", fn ->
      %{from: from, to: today, refusals: Repo.all(lines)}
    end)
  end

  @doc "Deletes the counts of each day before the day of `oldest`."
  @spec delete_before(DateTime.t()) :: :ok | :error
  def delete_before(oldest) do
    day = DateTime.to_date(oldest)

    result =
      Safely.run("delete the old counts of the refusals", fn ->
        Repo.delete_all(from(row in RefusalCount, where: row.day < ^day))
      end)

    if result == :error, do: :error, else: :ok
  end
end
