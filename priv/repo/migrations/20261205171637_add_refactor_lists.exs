defmodule Conductor.Repo.Migrations.AddRefactorLists do
  use Ecto.Migration

  # The Score row of each code review, as the StateKeeper records it, and the weekly refactor list of the TechLead
  # (dendral/conductor#210). The old code reads neither table, so a RollBack works on the new schema.
  def change do
    create table(:review_scores) do
      add :card, :string, null: false
      add :commit, :string, null: false
      add :round, :integer, null: false
      add :score, :integer, null: false
      add :reason, :text, null: false
      add :files, {:array, :string}, null: false
      add :recorded_at, :utc_datetime, null: false
    end

    create unique_index(:review_scores, [:card, :commit, :round])
    create index(:review_scores, [:recorded_at])

    create table(:refactor_lists, primary_key: false) do
      add :week, :string, primary_key: true
      add :items, {:array, :map}, null: false
      add :saved_at, :utc_datetime, null: false
    end
  end
end
