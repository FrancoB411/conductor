defmodule Conductor.Repo.Migrations.AddGrants do
  use Ecto.Migration

  # The Facts of an Account (dendral/conductor#72, ADR 0020): each grant of the Owner, and each use of a grant. The
  # StateKeeper alone writes them. A grant ends at its count, its Card's Done, its time limit or the Owner's withdraw;
  # its row stays, with the time and the reason of its end, so the record shows every grant and every use.
  # Times are Unix seconds, as the Clock Sensor gives them.
  def change do
    create table(:grants) do
      add :account, :string, null: false
      add :rule, :string, null: false
      add :card, :string
      add :count, :integer, null: false
      add :line, :text, null: false
      add :granted_by, :string, null: false
      add :via, :string, null: false
      add :granted_at, :integer, null: false
      add :expires_at, :integer, null: false
      add :ended_at, :integer
      add :ended_why, :string
    end

    create index(:grants, [:account])

    create table(:grant_uses) do
      add :grant_id, references(:grants), null: false
      add :tool, :string, null: false
      add :command, :text, null: false
      add :used_at, :integer, null: false
    end

    create index(:grant_uses, [:grant_id])
  end
end
