defmodule Conductor.Repo.Migrations.AddIndexOnStopsDelayedAt do
  # conductor#581: the Performance measures of today read the Stops that became a Delay in a period. The index keeps
  # that read short. It only adds: the old code of a blue and green deploy does not need it.
  use Ecto.Migration

  def change do
    create index(:stops, [:delayed_at])
  end
end
