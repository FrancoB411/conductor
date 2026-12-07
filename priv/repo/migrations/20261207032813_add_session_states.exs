defmodule Conductor.Repo.Migrations.AddSessionStates do
  use Ecto.Migration

  # The state of each running AI session from its hooks (dendral/conductor#121): the last hook that changed it, its time
  # from the Clock, what the session said, the sender of its prompt and the to-do list that the prompt names. The key is
  # the Card of an Engineer, or `tech-lead`. The StateKeeper alone writes it, so the state survives a restart of
  # Conductor, as the state file did. A table of its own, not a key of `card_states`: a RollBack starts the old code on
  # the database, and the old code reads no table that it does not know. Times are Unix seconds.
  def change do
    create table(:session_states, primary_key: false) do
      add :session, :string, primary_key: true
      add :hook, :string
      add :at, :integer
      add :text, :text
      add :from, :string
      add :list, :string
      add :seq, :integer, null: false
    end
  end
end
