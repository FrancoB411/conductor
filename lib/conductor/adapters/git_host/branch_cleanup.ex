defmodule Conductor.Adapters.GitHost.BranchCleanup do
  @moduledoc """
  Sorts the branches of a repo for the one-time cleanup of conductor#390 (`mix conductor.prune_branches`), and deletes
  the branches that master contains. It reads the branches through the GitHost Adapter, and asks git in a clone of the
  repo whether master contains each one, through the Shell Adapter.

  Each branch but master goes into one list:

  - `open`: the branch of an open pull request. It stays, though master contains it: its Engineer still works on it.
  - `merged`: a branch that master contains (`git merge-base --is-ancestor <branch> <master>`, at the commits that the
    Git host lists). Only these are deleted.
  - `unmerged`: each other branch. Master lacks its work, or git cannot tell, such as for a commit that the clone
    lacks. It stays, so no unmerged work is lost.
  """

  alias Conductor.Adapters.GitHost
  alias Conductor.Adapters.Shell

  @master "master"

  @typedoc "The branches of a repo but master, sorted into three lists, each sorted by name."
  @type lists :: %{
          master: String.t(),
          count: non_neg_integer(),
          open: [String.t()],
          merged: [String.t()],
          unmerged: [String.t()]
        }

  @doc """
  Fetches `origin` in the git clone `dir`, reads the branches of `repo` and the branches of its open pull requests, and
  sorts each branch: `{:ok, lists}`, or `{:error, why}` when a read fails.
  """
  @spec sort(String.t(), Path.t()) :: {:ok, lists()} | {:error, term()}
  def sort(repo, dir) do
    with :ok <- Shell.fetch(dir),
         {:ok, branches} <- GitHost.branches(repo),
         {:ok, open} <- GitHost.open_pull_branches(repo),
         {:ok, master} <- master(branches),
         do: {:ok, lists(branches, open, dir, master)}
  end

  @doc "Deletes each branch of `lists.merged`: the branches whose delete failed, each with its error."
  @spec delete(String.t(), lists()) :: [{String.t(), term()}]
  def delete(repo, lists) do
    for name <- lists.merged,
        name != @master,
        result = GitHost.delete_branch(repo, name),
        result != :ok,
        do: {name, result}
  end

  defp lists(branches, open, dir, master) do
    lists =
      branches
      |> Enum.reject(&(&1.name == @master))
      |> Enum.sort_by(& &1.name)
      |> Enum.group_by(&list(&1, open, dir, master), & &1.name)

    Map.merge(
      %{master: master, count: length(branches), open: [], merged: [], unmerged: []},
      lists
    )
  end

  defp master(branches) do
    case Enum.find(branches, &(&1.name == @master)) do
      %{commit: commit} -> {:ok, commit}
      nil -> {:error, "the repo has no branch #{@master}"}
    end
  end

  # Only a proven ancestor of master is merged; a branch that git cannot check stays.
  defp list(branch, open, dir, master) do
    cond do
      branch.name in open -> :open
      Shell.ancestor?(dir, branch.commit, master) == {:ok, true} -> :merged
      true -> :unmerged
    end
  end
end
