defmodule Conductor.Commands.ReportChange do
  @moduledoc """
  Writes one comment on a Card that names a change of an input the Owner approved with the move into Build
  (`Conductor.Core.Approval`, conductor#84), or a move back of the Card with its Reason (conductor#59). The comment
  tells the Owner what changed; the Card goes on. The CommandPicker picks it once for each change, and ObanUniqueJob
  drops a repeat.

  A text with no marker, such as the Reason of a move back, gets the marker `from=conductor`: else Conductor would take
  its own comment for one of a person, tell the Engineer of it, and hold the merge for an answer (conductor#696).

  Conductor signs the marker of an approved input (`GitHost.add_marker/2`, conductor#760).

  It asks the Authorizer first; only the system Scope and the Owner may report a change.
  """

  use Conductor.Command, name: :report_change, params: [card: "card", text: "text"]

  alias Conductor.Adapters.GitHost
  alias Conductor.Authorizer
  alias Conductor.Scope

  @doc "Writes the comment `text` on `card`, when `scope` may report a change."
  @spec run(Scope.t(), %{card: String.t(), text: String.t()}) :: :ok | {:error, term()}
  def run(%Scope{} = scope, %{card: card, text: text}) do
    with :ok <- Authorizer.authorize(scope, :report_change, card),
         do: write(card, text)
  end

  defp write(card, "<!-- approved-input-changed " <> _rest = text),
    do: GitHost.add_marker(card, text)

  defp write(card, "<!-- " <> _rest = text), do: GitHost.add_comment(card, text)

  defp write(card, text),
    do: GitHost.add_comment(card, "<!-- from=conductor -->\nConductor: #{text}")
end
