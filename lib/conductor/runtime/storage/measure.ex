defmodule Conductor.Runtime.Storage.Measure do
  @moduledoc """
  One Performance measure of one day or one week, one row of the `measures` table (conductor#94;
  `Conductor.Core.Measures`): the period (`2026-12-06` for a day, `2026-W49` for an ISO week, in UTC), its start, the
  name of the measure, its value (`%{"v" => value}`, so a number, a map and `"not measured"` fit one column), its goal
  (Speed or Reliability), its target (nil for none before conductor#581), and the time of the Clock Fact at which the StateKeeper saved it.
  The period and the name are unique, so a second run of the same period saves no second row. Only the StateKeeper
  writes this table (guides/architecture/boundary.md, rule 11).

  **Bound:** 9 rows for each day and each week of the last 400 days: under 4,200 rows of under 200 bytes, under 1 MB,
  after any uptime (guides/architecture/capacity.md).

  **Remover:** each time the StateKeeper saves the measures of a period, it deletes the rows whose period started more
  than 400 days before (`StateKeeper.MeasureTable`).

  **Home:** none: Conductor computes each period on read, as conductor#581 does for today. Card conductor#636
  deletes the table (docs/decisions/20261221001814-each-table-names-its-home.md). The tile "Cards done per day" reads its
  full days from this table (conductor#733), so that Card first gives the tile another source, or keeps the table.
  """

  use Ecto.Schema

  @type t :: %__MODULE__{}

  schema "measures" do
    field :period, :string
    field :from, :utc_datetime
    field :name, :string
    field :value, :map
    field :goal, :string

    # A float since conductor#581: the target of the change failure rate is a share, 0.15. SQLite keeps each value of
    # the column as it is written, so the old integer targets read as floats.
    field :target, :float
    field :saved_at, :utc_datetime
  end
end
