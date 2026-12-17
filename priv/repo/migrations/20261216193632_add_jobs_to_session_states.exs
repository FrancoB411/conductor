defmodule Conductor.Repo.Migrations.AddJobsToSessionStates do
  use Ecto.Migration

  # conductor#492: the state of a session keeps its background jobs that still run, and the time of the newest prompt
  # of the TechLead or of the Owner. Both columns have a default, so the old copy of a blue and green deploy writes its
  # rows with no change (ADR 0028).
  def change do
    alter table(:session_states) do
      add :jobs, :integer, null: false, default: 0
      add :prompted_at, :integer
    end
  end
end
