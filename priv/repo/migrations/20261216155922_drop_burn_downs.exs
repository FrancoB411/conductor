defmodule Conductor.Repo.Migrations.DropBurnDowns do
  use Ecto.Migration

  # The Contract Card of conductor#487 (guides/architecture/changing-code.md, "When Conductor Needs Two Cards"): no
  # code of lib/ reads or writes `burn_downs` since conductor#487, so the old copy and a RollBack work on a schema
  # without the table (ADR 0028, item 11). `down` makes the table again as 20261208000425_add_burn_downs.exs made it,
  # with no rows.
  def up do
    drop index(:burn_downs, [:day])
    drop table(:burn_downs)
  end

  def down do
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
