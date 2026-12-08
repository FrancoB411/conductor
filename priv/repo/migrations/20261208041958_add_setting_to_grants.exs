defmodule Conductor.Repo.Migrations.AddSettingToGrants do
  use Ecto.Migration

  # The grant "set <setting> to <value>" (dendral/conductor#336) names one runtime Setting and one value, so the TechLead
  # may save only that value. Each other grant holds nil in both. A RollBack starts the old code on this table, and the
  # old code reads only the columns that it names, so the two new columns do not break it.
  def change do
    alter table(:grants) do
      add :setting, :string
      add :value, :integer
    end
  end
end
