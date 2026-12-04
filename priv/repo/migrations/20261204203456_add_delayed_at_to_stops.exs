defmodule Conductor.Repo.Migrations.AddDelayedAtToStops do
  use Ecto.Migration

  # The time at which a Stop passed its time budget and became a Delay, or nil (dendral/conductor#83). The StateKeeper
  # writes it once. The old code does not read it, so a RollBack works on the new schema.
  def change do
    alter table(:stops) do
      add :delayed_at, :utc_datetime
    end
  end
end
