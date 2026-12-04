defmodule Conductor.Repo.Migrations.AddStops do
  use Ecto.Migration

  # One row for each Stop of a Card, written by the StateKeeper (dendral/conductor#53). A Card has one open Stop at
  # most. The StateKeeper deletes a Stop 56 days after its end.
  def change do
    create table(:stops) do
      add :card, :string, null: false
      add :engineer, :string
      add :cause, :string, null: false
      add :text, :text
      add :last_hook, :string
      add :began_at, :utc_datetime, null: false
      add :ended_at, :utc_datetime
      add :ended_by, :string
    end

    create unique_index(:stops, [:card], where: "ended_at IS NULL", name: :stops_one_open_stop)
    create index(:stops, [:ended_at])
  end
end
