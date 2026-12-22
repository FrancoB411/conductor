defmodule Conductor.Repo.Migrations.AddFailedDeploys do
  # conductor#671: the change failure rate counts each merge whose Deploy failed or rolled back. The failed-commit file
  # holds the last failure only. It only adds: the old code of a blue and green deploy does not need it.
  use Ecto.Migration

  def change do
    create table(:failed_deploys, primary_key: false) do
      add :commit, :string, primary_key: true
      add :step, :string
      add :at, :utc_datetime, null: false
    end
  end
end
