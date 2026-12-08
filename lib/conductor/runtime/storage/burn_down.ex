defmodule Conductor.Runtime.Storage.BurnDown do
  @moduledoc """
  One day of the burn-down of the roadmap milestone, one row of the `burn_downs` table (conductor#182;
  `Conductor.Core.BurnDown`): the UTC day, the count of the milestone's Cards (`total`, `closed`, `open`), and the time
  of the Clock Fact at which the StateKeeper saved it. The day is unique, so a day holds one row at most. Only the
  StateKeeper writes this table (guides/architecture/boundary.md, rule 11).

  **Bound:** 30 rows or fewer, one for each of the last 30 days, of under 100 bytes each: under 3 KB after any uptime
  (guides/architecture/capacity.md).

  **Remover:** each time the StateKeeper saves the row of a day, it deletes the rows older than that day and the 29
  days before it (`StateKeeper.BurnDownTable`).
  """

  use Ecto.Schema

  @type t :: %__MODULE__{}

  schema "burn_downs" do
    field :day, :date
    field :total, :integer
    field :closed, :integer
    field :open, :integer
    field :saved_at, :utc_datetime
  end
end
