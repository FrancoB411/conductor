defmodule Conductor.Repo.Migrations.AddActions do
  use Ecto.Migration

  # The Action log (dendral/conductor#59): one row for each run of a Command that ObanUniqueJob runs, with its Card (or
  # another key, such as `roadmap`), the Command, its Reason, its result, and the time of the last Clock Fact. The
  # StateKeeper alone writes it. A new table only adds to the schema, so the old code runs on it after a RollBack. The
  # index serves the read of one Card's log, oldest first.
  def change do
    create table(:actions) do
      add :card, :string, null: false
      add :command, :string, null: false
      add :reason, :text, null: false
      add :result, :text, null: false
      add :at, :utc_datetime, null: false
    end

    create index(:actions, [:card, :id])
  end
end
