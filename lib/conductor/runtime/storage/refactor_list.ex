defmodule Conductor.Runtime.Storage.RefactorList do
  @moduledoc """
  The refactor list of one week, one row of the `refactor_lists` table (conductor#210; `Conductor.Core.RefactorList`):
  the week as its key, the ranked Score rows, and the time of the `Clock` Fact at which the StateKeeper saved it. The
  week is the key, so a second weekly pass of the same week saves no second list. Only the StateKeeper writes this
  table (guides/architecture/boundary.md, rule 11).

  **Bound:** the lists of the last 12 weeks. A list holds at most 10 rows of about 3 KB each, so the table holds at most
  12 rows, under 400 KB, after any number of Card runs or any uptime (guides/architecture/capacity.md).

  **Remover:** at each weekly pass, after it saves the new list, the StateKeeper deletes each list but the 12 newest
  (`StateKeeper.RefactorTable`).

  **Home:** memory, rebuilt at start: the weekly pass computes each list again from Gitea
  (docs/decisions/20261221001814-each-table-names-its-home.md).
  """

  use Ecto.Schema

  @type t :: %__MODULE__{}

  @primary_key {:week, :string, autogenerate: false}
  schema "refactor_lists" do
    field :items, {:array, :map}
    field :saved_at, :utc_datetime
  end
end
