defmodule Conductor.DeployWorld.Migration do
  @moduledoc """
  The migration that commit B adds in the tests of conductor#109: it adds the table `b_items`. A real Deploy reads the
  migrations of the copy from `priv/repo/migrations`; the tests name this one in `config :conductor,
  Conductor.Runtime.Deploy, migrate: [migrations: ...]`, so no test writes a file into that folder.
  """

  use Ecto.Migration

  @doc "The version of the migration, as the timestamp of a migration file gives it."
  def version, do: 20_261_204_000_000

  def change do
    create table(:b_items) do
      add :name, :string
    end
  end
end
