defmodule Conductor.Runtime.StateKeeper.SessionEnds do
  @moduledoc """
  The tests' read of the `session_ends` table: the end of each Engineer session of a Card, as the StateKeeper recorded
  it (conductor#117). No code of lib/ reads the table yet, so this file lives here, not in lib/
  (docs/decisions/0016-no-test-helpers-in-lib.md). The EngineerState Sensor of conductor#121 adds the read of lib/.

  It waits until the running StateKeeper has handled each call it took before, so the read sees each Fact that a
  caller of `StateKeeper.update/1` sent. A test that calls it starts the StateKeeper first.
  """

  import Ecto.Query, only: [from: 2]

  alias Conductor.Core.Facts.SessionEnd
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.Storage.Repo
  alias Conductor.Runtime.Storage.SessionEnd, as: Row

  @doc "The ends of the sessions of the Engineer of `card`, the oldest first."
  @spec of_card(String.t()) :: [SessionEnd.t()]
  def of_card(card) do
    _state = :sys.get_state(StateKeeper)

    from(row in Row, where: row.card == ^card, order_by: [row.ended_at, row.id])
    |> Repo.all()
    |> Enum.map(&fact/1)
  end

  defp fact(row),
    do: %SessionEnd{
      card: row.card,
      exit_code: row.exit_code,
      started_at: row.started_at,
      ended_at: row.ended_at,
      tokens: tokens(row)
    }

  defp tokens(%Row{input_tokens: nil}), do: nil

  defp tokens(row),
    do: %{
      input: row.input_tokens,
      cache_write: row.cache_write_tokens,
      output: row.output_tokens,
      cache_read: row.cache_read_tokens
    }
end
