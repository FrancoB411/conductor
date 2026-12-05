defmodule Conductor.Repo.Migrations.AddSessionEnds do
  use Ecto.Migration

  # The end of each Engineer session, a Fact of its Card (dendral/conductor#117): the exit code of the AI Coding Tool,
  # its token counts, the start time that its wrapper sent and the time of the end. The StateKeeper alone writes it.
  # A table of its own, not a key of `card_states`: a RollBack starts the old code on the database, and the old code
  # cannot read a key of `card_states` that it does not know. The token counts are nil when the transcripts could not
  # be read. Times are Unix seconds.
  def change do
    create table(:session_ends) do
      add :card, :string, null: false
      add :exit_code, :integer, null: false
      add :started_at, :integer, null: false
      add :ended_at, :integer, null: false
      add :input_tokens, :integer
      add :cache_write_tokens, :integer
      add :output_tokens, :integer
      add :cache_read_tokens, :integer
    end

    create index(:session_ends, [:card])
  end
end
