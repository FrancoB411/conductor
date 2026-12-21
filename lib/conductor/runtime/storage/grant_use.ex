defmodule Conductor.Runtime.Storage.GrantUse do
  @moduledoc """
  One use of a grant, a Fact of an Account: one row of the `grant_uses` table (conductor#72). It names the grant, the
  tool and the command that the grant let run, and the time. Only the StateKeeper reads and writes the table
  (guides/architecture/boundary.md, rule 11).

  **Bound:** one row of the `grant_uses` table for each use. A grant's `count` limits its uses: at about 10 uses for
  each grant and 300 bytes each, the table holds about 50,000 rows, under 15 MB, after 1,000 Card runs
  (guides/architecture/capacity.md).

  **Remover:** none yet. A use stays as the record of the command that its grant let run.

  **Home:** none: nothing reads the table, and card conductor#636 deletes it
  (docs/decisions/20261221001814-each-table-names-its-home.md).
  """

  use Ecto.Schema

  @type t :: %__MODULE__{}

  schema "grant_uses" do
    field :grant_id, :integer
    field :tool, :string
    field :command, :string
    field :used_at, :integer
  end
end
