defmodule Conductor.Repo.Migrations.AddLoggedOutToSessionStates do
  use Ecto.Migration

  # conductor#564: the state of a session keeps whether its session lost its Claude login, until its next prompt. The
  # column has a default, so the old copy of a blue and green deploy writes its rows with no change (ADR 0028).
  def change do
    alter table(:session_states) do
      add :logged_out, :boolean, null: false, default: false
    end
  end
end
