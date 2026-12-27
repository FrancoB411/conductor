defmodule Conductor.Commands.MergePullRequest do
  @moduledoc """
  Merges a Card's pull request through the GitHost Adapter: the fix Command of the Check `PullRequestMerged`.
  It asks the Authorizer first; only the system Scope and the Owner may merge.

  **A merge with no second CI run** (conductor#777). In a repo of `config :conductor, :merge_without_second_ci`, the
  GitHost no longer refuses a branch behind master, so the Command keeps that rule itself. It reads the pull request and master right before the merge, because another merge may have moved master since
  the walk. It merges a branch behind master only when the walk found that the Card needs no second CI run (`master`, the
  commit of master that the walk compared with), and the new read says the same. Otherwise it updates the branch, as for a
  refused merge. One merge of a repo runs at a time, so two merges never compare with the same old master.

  When the GitHost refuses the merge, the Command tries to pass the Check (conductor#49;
  docs/decisions/20261205235729-commands-try-to-pass-their-checks.md):

  - A branch behind master (the GitHost's refusal `{:behind_master, head, why}`): it updates the branch from master
    and gives `{:ok, :branch_updated}`, no error. CI runs on the new commit, and the walk merges that commit. So only a
    merge gives `:ok`, which the StateKeeper reads as the merge of the head (conductor#491).
  - A branch that the GitHost cannot update, as master changed the same lines: the conflict is the Engineer's. The
    Command stops, and the next walk stops at MasterCurrent, whose fix (UpdateBranch) types the GitHost's reason into
    the Engineer's session once for the newest commit. The Engineer's push gives a new commit, and the merge runs again.
  - A branch with a newer commit than the one the merge names (`{:head_moved, head, newest}`): the Command stops, and
    updates no branch (conductor#728). An old commit never becomes the newest again. CI runs on the new commit, and the
    walk picks a new merge for it.
  - A Card in no column of the Board: it puts the Card in Draft with one comment (`Conductor.Commands.Board.Draft`), and
    stops. The Owner's move into Build approves it again. A Card of another project stays where it is, and the Command
    merges nothing and gives the refusal that names the Board project (conductor#17).
  - A pull request that is merged already: the GitHost gives `:ok`, and the Command succeeds, as its goal is done
    (conductor#307). A newer job may have merged it, or Gitea may have merged it and answered an error.
  - A Card with no pull request (`{:no_pull_request, card}`): the Command stops. The walk stops at PullRequestOpen
    first, and the Engineer opens one.

  A stop gives `{:cancel, reason}`, so Oban runs the Command no more. Any other refusal gives its error, and Oban tries
  again.
  """

  use Conductor.Command,
    name: :merge_pull_request,
    moves_card: true,
    params: [card: "card", head: "head"],
    optional: [master: "master"],
    input: [:head]

  alias Conductor.Adapters.GitHost
  alias Conductor.Authorizer
  alias Conductor.Commands.Board.Draft
  alias Conductor.Core.SecondCI
  alias Conductor.Scope

  @doc "Merges the pull request of `card` at its newest commit `head`, when `scope` may merge."
  @spec run(Scope.t(), %{
          required(:card) => String.t(),
          required(:head) => String.t(),
          optional(:master) => String.t() | nil
        }) ::
          :ok | {:ok, :branch_updated} | {:cancel, term()} | {:error, term()}
  def run(%Scope{} = scope, %{card: card, head: head} = params) do
    with :ok <- Authorizer.authorize(scope, :merge_pull_request, card) do
      case merge(card, head, params[:master]) do
        {:error, {:not_in_project, _project}} = refusal ->
          Draft.put(card, :merge_pull_request, refusal)

        {:error, {:behind_master, _head, _why}} ->
          card |> GitHost.update_branch() |> updated() |> stop()

        merged_or_error ->
          stop(merged_or_error)
      end
    end
  end

  # The merge, after the fresh compare with master in a repo with `merge_without_second_ci`.
  defp merge(card, head, master) do
    repo = card |> String.split("#", parts: 2) |> hd()

    if repo in Application.fetch_env!(:conductor, :merge_without_second_ci),
      do: one_at_a_time(repo, fn -> merge_current(card, head, master) end),
      else: GitHost.merge(card, head)
  end

  # Only the copy of Conductor that holds the lock runs Commands, so a lock of this node is enough.
  defp one_at_a_time(repo, merge),
    do: :global.trans({{__MODULE__, repo}, self()}, merge, [node()])

  defp merge_current(card, head, master) do
    case GitHost.pull_request(card) do
      # The newest commit of the open pull request lacks the commit `behind` of master.
      {:ok, %{merged: false, head: ^head, behind: behind} = pull} when is_binary(behind) ->
        if no_second_ci?(card, pull, master),
          do: GitHost.merge(card, head),
          else: {:error, {:behind_master, head, "master moved to #{behind}"}}

      {:ok, _current} ->
        GitHost.merge(card, head)

      error ->
        error
    end
  end

  # nil `master`: the walk saw the newest master, so it compared no files. A failed read keeps the second CI run.
  defp no_second_ci?(_card, _pull, nil), do: false

  defp no_second_ci?(card, pull, _master) do
    case GitHost.newer_master(card, pull.number, pull.head, pull.behind) do
      {:ok, read} -> not SecondCI.needed?(read)
      _failed -> false
    end
  end

  # An update of the branch is done, but it merged nothing.
  defp updated(:ok), do: {:ok, :branch_updated}
  defp updated(error), do: error

  # A refusal that no second try can change stops the Command; any other result stays as it is.
  defp stop({:error, {:conflict, _reason} = reason}), do: {:cancel, reason}
  defp stop({:error, {:head_moved, _head, _newest} = reason}), do: {:cancel, reason}
  defp stop({:error, {:no_pull_request, _card} = reason}), do: {:cancel, reason}
  defp stop(result), do: result
end
