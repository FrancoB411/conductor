defmodule Conductor.Repo.Migrations.AddRefusedToSessionStates do
  use Ecto.Migration

  # conductor#512: the state of a session keeps the refusal of the AI Coding Tool's guard that the session is stuck on,
  # and how it is stuck. The column may be null, so the old copy of a blue and green deploy writes its rows with no
  # change (ADR 0028). The column `prompted_at` and the table `refusals`, which this Card stops reading, stay for the old
  # copy: a Contract Card drops them (guides/architecture/changing-code.md, "When Conductor Needs Two Cards").
  def change do
    alter table(:session_states) do
      add :refused, :map
    end
  end
end
