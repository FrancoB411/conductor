defmodule Conductor.Commands.ApproveMerge do
  @moduledoc """
  Records the Owner's approval of the merge of an Irreversible Card (conductor#652). The Owner writes "merge
  <repo>#<n>" in the TechLead's chat, and the line makes one grant of the TechLead for that Card
  (`Conductor.Authorizer.GrantLine`). The TechLead then sends this Command through the API. The route spends the grant
  when ObanUniqueJob keeps the Command, and the Reason of the Command names the Owner's line.

  The Command writes the signed merge marker on the Card (`Conductor.Core.Approval.merge_text/3`). The marker names the
  newest approval of the Card; before Conductor wrote that approval, the Command fails and Oban tries it again
  (conductor#760). The GitHost Sensor reads
  it back into the Owner's approval, so a restart reads the same grant. The Check `Reversible` then passes, and the
  Card follows the path of a reversible Card: its turn of the merge queue, one update of its branch, CI, and the merge
  by Conductor (guides/architecture/card-lifecycle.md, "The Owner's two approvals").

  It asks the Authorizer first; only the system Scope, the Owner and the TechLead with a live grant for the Card may
  approve a merge.
  """

  use Conductor.Command,
    name: :approve_merge,
    params: [card: "card", line: "line"],
    tool: [
      args: [card: "the Card, as <repo>#<n>"]
    ]

  alias Conductor.Adapters.GitHost
  alias Conductor.Authorizer
  alias Conductor.Core.Approval
  alias Conductor.Scope

  @doc "Writes the merge marker of `card` with the Owner's grant `line`, when `scope` may approve the merge."
  @spec run(Scope.t(), %{card: String.t(), line: String.t()}) :: :ok | {:error, term()}
  def run(%Scope{} = scope, %{card: card, line: line}) do
    with :ok <- Authorizer.authorize(scope, :approve_merge, %{card: card, granted: []}),
         {:ok, %{texts: texts}} <- GitHost.markers(card),
         {:ok, approval} <- approval(card, texts),
         do: GitHost.add_marker(card, Approval.merge_text(card, approval, line))
  end

  defp approval(card, texts) do
    case Approval.newest_key(card, texts) do
      nil -> {:error, :no_approval}
      key -> {:ok, key}
    end
  end
end
