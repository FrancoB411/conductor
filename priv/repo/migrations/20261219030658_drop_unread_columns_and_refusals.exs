defmodule Conductor.Repo.Migrations.DropUnreadColumnsAndRefusals do
  use Ecto.Migration

  # The Contract Card of conductor#528 (guides/architecture/changing-code.md, "When Conductor Needs Two Cards"): no
  # code of lib/ reads or writes stops.engineer and stops.last_hook since conductor#528, nor session_states.prompted_at
  # and the table refusals since conductor#512. So the old copy and a RollBack work on a schema without them (ADR 0028,
  # item 11). `down` makes each again as 20261203000000_add_stops.exs, 20261216193632_add_jobs_to_session_states.exs
  # and 20261205191109_add_refusals.exs made them, with no rows.
  def up do
    alter table(:stops) do
      remove :engineer
      remove :last_hook
    end

    alter table(:session_states) do
      remove :prompted_at
    end

    drop index(:refusals, [:card, :commit, :command])
    drop table(:refusals)
  end

  def down do
    alter table(:stops) do
      add :engineer, :string
      add :last_hook, :string
    end

    alter table(:session_states) do
      add :prompted_at, :integer
    end

    create table(:refusals) do
      add :card, :string, null: false
      add :commit, :string, null: false
      add :tool, :string, null: false
      add :command, :text, null: false
      add :reason, :text, null: false
      add :line, :text, null: false
      add :refused_at, :integer, null: false
      add :answered_at, :integer
    end

    create unique_index(:refusals, [:card, :commit, :command])
  end
end
