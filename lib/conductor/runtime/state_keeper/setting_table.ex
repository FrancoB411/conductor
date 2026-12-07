defmodule Conductor.Runtime.StateKeeper.SettingTable do
  @moduledoc """
  The helper of the StateKeeper that reads and writes the `settings` table (conductor#203;
  `Conductor.Runtime.Storage.Setting`). Only the StateKeeper's helpers call it, so the StateKeeper stays the one owner
  of the tables (guides/architecture/boundary.md, rule 11). Each reader reads the table at its next pass, so a saved
  Setting holds at once, with no restart, and after a restart too.

  No function raises (`StateKeeper.Safely`): a failed read or write gives `:error` and one error line in the log.
  """

  alias Conductor.Runtime.StateKeeper.Safely
  alias Conductor.Runtime.Storage.Repo
  alias Conductor.Runtime.Storage.Setting

  @doc "The saved text of each row, by its name: an empty map before the first save."
  @spec all() :: {:ok, %{String.t() => String.t()}} | :error
  def all,
    do:
      Safely.run("read the Settings", fn -> Map.new(Repo.all(Setting), &{&1.name, &1.value}) end)

  @doc """
  Saves each value of `values` (a name and its text or number) at `now`, the time of the last Clock Fact (nil before
  the first one), in one transaction.
  """
  @spec save(%{String.t() => term()}, DateTime.t() | nil) :: :ok | :error
  def save(values, now) do
    at = now && DateTime.truncate(now, :second)
    rows = for {name, value} <- values, do: %{name: name, value: to_string(value), saved_at: at}

    case Safely.run("save the Settings", fn ->
           Repo.insert_all(Setting, rows,
             on_conflict: {:replace, [:value, :saved_at]},
             conflict_target: [:name]
           )
         end) do
      {:ok, _count} -> :ok
      :error -> :error
    end
  end
end
