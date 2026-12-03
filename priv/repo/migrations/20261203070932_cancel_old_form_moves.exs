defmodule Conductor.Repo.Migrations.CancelOldFormMoves do
  use Ecto.Migration

  # dendral/conductor#79 (docs/decisions/0024-cancel-old-form-moves-at-deploy.md): ObanUniqueJob runs only the move
  # Card Command that carries its column. The start of the deploy runs this migration before Oban and the StateKeeper.
  # It cancels each move job kept in the old form, with the column only in the fingerprint, that has not run. It
  # deletes the saved Facts of each Card of such a job, so the StateKeeper publishes the Card's Event on its next read,
  # and the CommandPicker picks the move again in the new form when the Card still needs it.

  @old_form_moves """
  worker = 'Conductor.Runtime.ObanUniqueJob'
  AND state NOT IN ('completed', 'discarded', 'cancelled')
  AND json_extract(args, '$.command') = 'move_card'
  AND json_extract(args, '$.column') IS NULL
  """

  def up do
    execute("""
    DELETE FROM card_states
    WHERE card IN (SELECT json_extract(args, '$.card') FROM oban_jobs WHERE #{@old_form_moves})
    """)

    execute("""
    UPDATE oban_jobs
    SET state = 'cancelled', cancelled_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now')
    WHERE #{@old_form_moves}
    """)
  end

  # A cancelled job stays cancelled: ObanUniqueJob no longer runs the old form. The StateKeeper saves the Facts again on
  # its next read.
  def down, do: :ok
end
