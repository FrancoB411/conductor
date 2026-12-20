defmodule Conductor.Commands.UpdateBranch do
  @moduledoc """
  Updates the branch of a Card's pull request from master through the GitHost Adapter: the fix Command of the Check
  MasterCurrent (conductor#49; docs/decisions/20261205235729-commands-try-to-pass-their-checks.md). The update is a
  new commit, so CI runs on the newest master, and a merge of another Card never stops this one.

  When the GitHost cannot update the branch, as master changed the same lines, the conflict is the Engineer's to fix:
  the AI Session Adapter types the GitHost's reason into the Engineer's session, with the commit it names (`head`). The
  Command also names the newest commit of master that the branch lacks (`master`), and ObanUniqueJob keys it by both
  (conductor#574): the Engineer gets one line for each commit and master commit, and an update that changed nothing
  never drops the update for a newer master. A job kept from before conductor#574 names no master. With no Engineer
  running on the Card, it fails, and ObanUniqueJob tries it again, as TellEngineer does.

  The GitHost ends a refused update as done when a fresh read shows the branch holds master (conductor#495). So a
  branch that holds master gives no Conductor error. On a short fault of the Git host while the branch lacks master,
  the Command fails, and ObanUniqueJob tries it again (conductor#588).

  A merged pull request gives `:ok` from the GitHost, so the Command succeeds: a merged branch needs no update
  (conductor#307). A Card with no pull request stops the Command (`{:cancel, {:no_pull_request, card}}`): the walk stops
  at PullRequestOpen first, and the Engineer opens one.

  It asks the Authorizer first; only the system Scope and the Owner may update a branch.
  """

  use Conductor.Command,
    name: :update_branch,
    moves_card: true,
    params: [card: "card", head: "head"],
    optional: [master: "master"],
    input: [:head, :master]

  alias Conductor.Adapters.AISession
  alias Conductor.Adapters.GitHost
  alias Conductor.Authorizer
  alias Conductor.Scope

  @doc """
  Updates the branch of `card` from master, when `scope` may do it; on a conflict, tells the Engineer the reason, and
  names `head`.
  """
  @spec run(Scope.t(), %{card: String.t(), head: String.t()}) ::
          :ok | {:cancel, {:no_pull_request, String.t()}} | {:error, term()}
  def run(%Scope{} = scope, %{card: card, head: head}) do
    with :ok <- Authorizer.authorize(scope, :update_branch, card),
         {:error, refusal} <- GitHost.update_branch(card),
         do: refused(card, head, refusal)
  end

  defp refused(card, head, {:conflict, reason}), do: tell(card, head, reason)
  defp refused(_card, _head, {:no_pull_request, _no_pull} = reason), do: {:cancel, reason}
  defp refused(_card, _head, reason), do: {:error, reason}

  defp tell(card, head, reason) do
    if AISession.running?(card),
      do: AISession.tell_conflict(card, head, reason),
      else: {:error, :not_running}
  end
end
