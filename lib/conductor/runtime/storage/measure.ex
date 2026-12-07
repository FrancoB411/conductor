defmodule Conductor.Runtime.Storage.Measure do
  @moduledoc """
  One Performance measure of one day or one week, one row of the `measures` table (conductor#94;
  `Conductor.Core.Measures`): the period (`2026-12-06` for a day, `2026-W49` for an ISO week, in UTC), its start, the
  name of the measure, its value (`%{"v" => value}`, so a number, a map and `"not measured"` fit one column), its goal
  (Speed or Reliability), its target (nil for none), and the time of the Clock Fact at which the StateKeeper saved it.
  The period and the name are unique, so a second run of the same period saves no second row. Only the StateKeeper
  writes this table (guides/architecture/boundary.md, rule 11).

  **Bound:** 9 rows for each day and each week of the last 400 days: about 4,100 rows of under 200 bytes, under 1 MB,
  after any uptime (guides/architecture/capacity.md).

  **Remover:** each time the StateKeeper saves the measures of a period, it deletes the rows whose period started more
  than 400 days before (`StateKeeper.MeasureTable`).
  """

  use Ecto.Schema

  @type t :: %__MODULE__{}

  schema "measures" do
    field :period, :string
    field :from, :utc_datetime
    field :name, :string
    field :value, :map
    field :goal, :string
    field :target, :integer
    field :saved_at, :utc_datetime
  end
end
