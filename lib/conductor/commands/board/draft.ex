defmodule Conductor.Commands.Board.Draft do
  @moduledoc """
  Puts the Card of a running Command in Draft when the Card is in no column of the Board (conductor#49). A Command that
  needs its Card on the Board, such as the merge or the move, calls it when the GitHost finds the Card in no column. The
  Card is then in Draft, where the Owner's move into Build approves it again, with one comment that says so.

  It acts on that one Card only: Conductor never sweeps the Board for Cards with no column, and a Card that the Owner
  takes off the Board gets no Command (conductor#58). It never takes a Card of another project, such as a Card of the
  harness's board: the Command then gives its own refusal, which names the Board project, and merges or moves nothing
  (conductor#17). It is no Command, so it lives in a folder of its own, which
  `Conductor.CommandFiles` does not read.
  """

  alias Conductor.Adapters.GitHost

  @doc """
  Adds `card` to the Draft column and writes one comment that names the Command `command`. It gives
  `{:cancel, :not_on_board}` once the Card is in Draft, so ObanUniqueJob runs the Command no more: the Owner decides.
  A Card of another project gives the Command's own `refusal`, with no add. A failed add gives its error, and Oban
  tries again.
  """
  @spec put(String.t(), atom(), {:error, term()}) :: {:cancel, :not_on_board} | {:error, term()}
  def put(card, command, refusal) do
    case GitHost.add(card, "Draft") do
      :ok ->
        # The Card is in Draft now, so a failed comment stops the Command too: a second run would find the Card on the
        # Board, and the merge does not run for a Card in Draft.
        _comment = GitHost.add_comment(card, comment(command))
        {:cancel, :not_on_board}

      {:error, {:other_project, _title}} ->
        refusal

      error ->
        error
    end
  end

  defp comment(command),
    do:
      "Conductor ran the Command `#{command}` for this Card and found it on no column of the Board. Conductor put it " <>
        "in Draft. The Owner's move into Build approves it again. <!-- from=conductor -->"
end
