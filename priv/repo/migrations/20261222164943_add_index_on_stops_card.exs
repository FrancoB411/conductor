defmodule Conductor.Repo.Migrations.AddIndexOnStopsCard do
  # conductor#697: the lanes and the Performance measures of today read the Stops of a few named Cards. The index keeps
  # that read short; with none, SQLite reads the whole table. It only adds: the old code of a blue and green deploy does
  # not need it.
  use Ecto.Migration

  def change do
    create index(:stops, [:card])
  end
end
