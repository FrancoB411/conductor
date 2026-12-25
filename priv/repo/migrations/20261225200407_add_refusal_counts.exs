defmodule Conductor.Repo.Migrations.AddRefusalCounts do
  # conductor#761: how often each rule of Conductor refused or warned a session, by day, hook, rule and Role. The table
  # holds no command and no text. It only adds: the old code of a blue and green deploy does not need it. A table of
  # the same name held the refusals of the AI Coding Tool's own guard until 20261219030658 dropped it.
  use Ecto.Migration

  def change do
    create table(:refusals, primary_key: false) do
      add :day, :date, primary_key: true
      add :hook, :string, primary_key: true
      add :rule, :string, primary_key: true
      add :role, :string, primary_key: true
      add :count, :integer, null: false
    end
  end
end
