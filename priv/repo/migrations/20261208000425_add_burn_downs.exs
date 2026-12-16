defmodule Conductor.Repo.Migrations.AddBurnDowns do
  use Ecto.Migration

  # The daily burn-down of the roadmap milestone (dendral/conductor#182): one row for each UTC day, with the count of the
  # milestone's Cards, closed and open, at the first Clock Fact of the day. Expand only (ADR 0028, item 11): the old code
  # reads no such table, so a RollBack works on the new schema.
  #
  # No module of lib/ owns `burn_downs` since conductor#487, so this migration declares the table
  # (guides/architecture/capacity.md).
  #
  # **Bound:** 30 rows or fewer, as the last StateKeeper that wrote the table left it. No code reads or writes it, so it
  # grows no more.
  #
  # **Remover:** the Contract Card conductor#488 drops the table once no running copy of Conductor reads it
  # (guides/architecture/changing-code.md, "When Conductor Needs Two Cards").
  def change do
    create table(:burn_downs) do
      add :day, :date, null: false
      add :total, :integer, null: false
      add :closed, :integer, null: false
      add :open, :integer, null: false
      add :saved_at, :utc_datetime, null: false
    end

    create unique_index(:burn_downs, [:day])
  end
end
