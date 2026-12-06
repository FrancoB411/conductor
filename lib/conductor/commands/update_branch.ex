defmodule Conductor.Commands.UpdateBranch do
  @moduledoc """
  Updates the branch of a Card's pull request from master through the GitHost Adapter: the fix Command of the Check
  MasterCurrent (conductor#49; docs/decisions/20261205235729-commands-try-to-pass-their-checks.md). The update is a
  new commit, so CI runs on the newest master, and a merge of another Card never stops this one.

  When the GitHost cannot update the branch, as master changed the same lines, the conflict is the Engineer's to fix:
  the AI Session Adapter types the GitHost's reason into the Engineer's session, with the commit it names (`head`). The
  CommandPicker keys the Command by that commit, so the Engineer gets one line for each commit. With no Engineer
  running on the Card, it fails, and ObanUniqueJob tries it again, as TellEngineer does.

  It asks the Authorizer first; only the system Scope and the Owner may update a branch.
  """

  use Conductor.Command, name: :update_branch, params: [card: "card", head: "head"]

  alias Conductor.Adapters.AISession
  alias Conductor.Adapters.GitHost
  alias Conductor.Authorizer
  alias Conductor.Scope

  @doc """
  Updates the branch of `card` from master, when `scope` may do it; on a conflict, tells the Engineer the reason, and
  names `head`.
  """
  @spec run(Scope.t(), %{card: String.t(), head: String.t()}) :: :ok | {:error, term()}
  def run(%Scope{} = scope, %{card: card, head: head}) do
    with :ok <- Authorizer.authorize(scope, :update_branch, card) do
      case GitHost.update_branch(card) do
        {:error, {:conflict, reason}} -> tell(card, head, reason)
        updated_or_error -> updated_or_error
      end
    end
  end

  defp tell(card, head, reason) do
    if AISession.running?(card),
      do: AISession.tell_conflict(card, head, reason),
      else: {:error, :not_running}
  end
end
