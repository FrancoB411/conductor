defmodule Conductor.DeployWorld.ExitingMigration do
  @moduledoc """
  A migration that exits instead of raising, for the tests of conductor#109: `Deploy.Migrations` must report an exit
  of a migration as a failure, as it reports an error.
  """

  use Ecto.Migration

  def change, do: exit(:the_migration_exited)
end
