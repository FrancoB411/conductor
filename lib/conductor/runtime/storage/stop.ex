defmodule Conductor.Runtime.Storage.Stop do
  @moduledoc """
  One Stop of a Card, one row of the `stops` table (conductor#53): its Card, its Cause (one of the fixed list of
  `Conductor.Core.Stops`), its text (the Engineer's last message), its start, its end (nil while it is open), who or
  what ended it, and the time at which it passed its time budget and became a Delay (nil for none; conductor#83). Only
  the StateKeeper calls `Repo` for this table (guides/architecture/boundary.md, rule 11).

  **Bound:** one row of the `stops` table for each Stop. After 1,000 Card runs, at about 10 Stops for each Card and at
  most 4,000 characters of text each, the table holds about 10,000 rows, under 50 MB (guides/architecture/capacity.md).

  **Remover:** the StateKeeper deletes the rows that ended more than 56 days ago, once a day.

  **Home:** memory, rebuilt at start, for each open Stop: the StateKeeper derives it again from the Facts and the job
  queue. Conductor's own record for each ended Stop: no Card holds its times
  (docs/decisions/20261221001814-each-table-names-its-home.md).
  """

  use Ecto.Schema

  @type t :: %__MODULE__{}

  schema "stops" do
    field :card, :string
    field :cause, :string
    field :text, :string
    field :began_at, :utc_datetime
    field :ended_at, :utc_datetime
    field :ended_by, :string
    field :delayed_at, :utc_datetime
  end
end
