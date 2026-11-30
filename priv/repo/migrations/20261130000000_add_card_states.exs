defmodule Conductor.Repo.Migrations.AddCardStates do
  use Ecto.Migration

  # One row for each open Card: the StateKeeper writes it when the Card's Facts change, and deletes it at Done
  # (dendral/conductor#37).
  def change do
    create table(:card_states, primary_key: false) do
      add :card, :string, primary_key: true
      add :facts, :map, null: false
      timestamps(type: :utc_datetime, inserted_at: false)
    end
  end
end
