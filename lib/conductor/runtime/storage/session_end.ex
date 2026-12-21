defmodule Conductor.Runtime.Storage.SessionEnd do
  @moduledoc """
  The end of one Engineer session, a Fact of its Card: one row of the `session_ends` table (conductor#117). It holds
  the exit code of the AI Coding Tool, the start and the end of the session, and its token counts. Only the StateKeeper
  reads and writes the table (guides/architecture/boundary.md, rule 11).

  **Bound:** one row of the `session_ends` table for each session of an Engineer, of about 100 bytes. A Card has one
  session for each start of its Engineer, and a few at most. After 1,000 Card runs, at 5 sessions each, the table holds
  5,000 rows, under 1 MB (guides/architecture/capacity.md).

  **Remover:** none yet. A row stays after its Card's Done, as the record of what each Card cost: the daily sums of
  token use, a later Card, read it.

  **Home:** none: no code reads the table since conductor#581, and card conductor#636 deletes it
  (docs/decisions/20261221001814-each-table-names-its-home.md).
  """

  use Ecto.Schema

  @type t :: %__MODULE__{}

  schema "session_ends" do
    field :card, :string
    field :exit_code, :integer
    field :started_at, :integer
    field :ended_at, :integer
    field :input_tokens, :integer
    field :cache_write_tokens, :integer
    field :output_tokens, :integer
    field :cache_read_tokens, :integer
  end
end
