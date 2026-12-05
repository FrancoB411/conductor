defmodule Conductor.Commands.MergePullRequest do
  @moduledoc """
  Merges a Card's pull request through the GitHost Adapter: the fix Command of the Check `PullRequestMerged`.
  It asks the Authorizer first; only the system Scope and the Owner may merge.
  """

  use Conductor.Command, name: :merge_pull_request, params: [card: "card", head: "head"]

  alias Conductor.Adapters.GitHost
  alias Conductor.Authorizer
  alias Conductor.Scope

  @doc "Merges the pull request of `card` at its newest commit `head`, when `scope` may merge."
  @spec run(Scope.t(), %{card: String.t(), head: String.t()}) :: :ok | {:error, term()}
  def run(%Scope{} = scope, %{card: card, head: head}) do
    with :ok <- Authorizer.authorize(scope, :merge_pull_request, card),
         do: GitHost.merge(card, head)
  end
end
