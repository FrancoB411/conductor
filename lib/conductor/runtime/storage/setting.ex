defmodule Conductor.Runtime.Storage.Setting do
  @moduledoc """
  One runtime Setting, one row of the `settings` table (conductor#203; guides/architecture/ui-and-operations.md,
  section 3): its name, its value as text, and the time of the Clock Fact at which the StateKeeper saved it. The name
  is the key, so a save replaces the row. Each Setting that the Owner saves is a name of
  `Conductor.Core.EngineerLimit`; two more rows keep the week in which the Engineer limit last followed the change
  failure rate (`limit_moved_in`) and the sentence that told the Owner why (`limit_change`). Only the StateKeeper
  reads and writes the table (guides/architecture/boundary.md, rule 11), so a saved Setting stays after a restart.

  **Bound:** one row for each name: 4 Settings and the 2 rows of the limit's move, 6 rows of under 200 bytes, after
  any number of Card runs (guides/architecture/capacity.md).

  **Remover:** none is needed: each save replaces the row of its name, so the table never holds more rows than names.

  **Home:** Conductor's own record: the Owner's word has no other home
  (docs/decisions/20261221001814-each-table-names-its-home.md).
  """

  use Ecto.Schema

  @type t :: %__MODULE__{}

  @primary_key {:name, :string, autogenerate: false}
  schema "settings" do
    field :value, :string
    field :saved_at, :utc_datetime
  end
end
