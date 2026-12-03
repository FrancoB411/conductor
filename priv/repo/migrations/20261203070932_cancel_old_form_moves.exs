defmodule Conductor.Repo.Migrations.CancelOldFormMoves do
  use Ecto.Migration

  # dendral/conductor#79 (docs/decisions/0024-cancel-old-form-moves-at-deploy.md): ObanUniqueJob runs only the move
  # Card Command that carries its column. The start of the deploy runs this migration before Oban and the StateKeeper.
  # It cancels each move job kept in the old form, with the column only in the fingerprint, that has not run. It
  # removes only the saved column of each Card of such a job, and keeps its other Facts, such as its FailedCommits. The
  # next Column Fact of the Board Sensor then changes the Card's Facts, so the StateKeeper publishes the Card's Event,
  # and the CommandPicker picks the move again in the new form when the Card still needs it. A one-time data migration
  # may write `card_states` and `oban_jobs` past the StateKeeper and Oban: neither runs yet (ADR 0024).

  @old_form_moves """
  worker = 'Conductor.Runtime.ObanUniqueJob'
  AND state NOT IN ('completed', 'discarded', 'cancelled')
  AND json_extract(args, '$.command') = 'move_card'
  AND json_extract(args, '$.column') IS NULL
  """

  def up do
    execute("""
    UPDATE card_states
    SET facts = json_remove(facts, '$.column')
    WHERE card IN (SELECT json_extract(args, '$.card') FROM oban_jobs WHERE #{@old_form_moves})
    """)

    execute("""
    UPDATE oban_jobs
    SET state = 'cancelled', cancelled_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now')
    WHERE #{@old_form_moves}
    """)
  end

  # A cancelled job stays cancelled: ObanUniqueJob no longer runs the old form. The StateKeeper saves the column again on
  # its next read.
  def down, do: :ok
end
