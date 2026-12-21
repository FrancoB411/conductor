defmodule Conductor.Repo.Migrations.DropCardStates do
  use Ecto.Migration

  # This migration is the Contract Card of conductor#545 (guides/architecture/changing-code.md, "When Conductor Needs
  # Two Cards"). Since conductor#545, no code of lib/ reads or writes the table card_states. The Sensors read each Card
  # from Gitea after a start. So the old copy and a RollBack work on a schema without the table (conductor#546).
  # `down` makes the table again with no rows, as 20261130000000_add_card_states.exs made it.
  def up do
    drop table(:card_states)
  end

  def down do
    create table(:card_states, primary_key: false) do
      add :card, :string, primary_key: true
      add :facts, :map, null: false
      timestamps(type: :utc_datetime, inserted_at: false)
    end
  end
end
