defmodule Conductor.Repo.Migrations.AddSettings do
  use Ecto.Migration

  # The runtime Settings that the Owner saves (dendral/conductor#203): one row for each name, with its value as text and
  # the time of the Clock Fact of its save. The StateKeeper alone writes it, so a saved Setting stays after a restart.
  # A table of its own: a RollBack starts the old code on the database, and the old code reads no table that it does
  # not know.
  def change do
    create table(:settings, primary_key: false) do
      add :name, :string, primary_key: true
      add :value, :string, null: false
      add :saved_at, :utc_datetime
    end
  end
end
