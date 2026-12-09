defmodule Conductor.BranchCleanup do
  @moduledoc """
  Sorts the branches of a repo for the one-time cleanup of conductor#390 (`mix conductor.prune_branches`), and deletes
  only the branches of the list that the Owner approved. It reads the branches through the GitHost Adapter, and asks git
  in a clone of the repo whether master contains each one, through the Shell Adapter.

  Each branch but master goes into one list (`sort/2`):

  - `open`: the branch of an open pull request. It stays, though master contains it: its Engineer still works on it.
  - `merged`: a branch that master contains (`git merge-base --is-ancestor <branch> <master>`, at the commits that the
    Git host lists).
  - `unmerged`: each other branch. Master lacks its work, or git cannot tell, such as for a commit that the clone
    lacks. It stays, so no unmerged work is lost.

  The Owner approves the `merged` list of a dry-run. The delete takes that approved list, each branch with its commit
  (`read_approved/1`), and deletes a branch only when it is still `merged` at the same commit (`plan/2`). Each other
  branch of the approved list changed since the dry-run: it stays, and the plan names it with the change. A branch that
  master contains but the approved list lacks stays too, and the plan names it.

  It is a boundary of its own, the Owner tool's, and not an Adapter: it calls two Adapters, GitHost and Shell, and an
  Adapter never calls another (guides/architecture/modules.md, section 7). The task classifies into it.
  """

  use Conductor.Boundaries.Declare,
    top_level?: true,
    deps: [{Conductor, :compile}, Conductor.Adapters],
    exports: []

  alias Conductor.Adapters.GitHost
  alias Conductor.Adapters.Shell

  @master "master"

  @typedoc """
  The branches of a repo but master, sorted into three lists, each sorted by name, and the commit of each branch by
  name.
  """
  @type lists :: %{
          master: String.t(),
          count: non_neg_integer(),
          commits: %{String.t() => String.t()},
          open: [String.t()],
          merged: [String.t()],
          unmerged: [String.t()]
        }

  @typedoc "An approved branch: its name and its commit at the dry-run."
  @type approved :: {name :: String.t(), commit :: String.t()}

  @typedoc """
  What the delete does with an approved list: `delete`, the branches it deletes; `changed`, each approved branch that
  changed since the dry-run, with the change; `unlisted`, each branch that master contains but the list lacks.
  """
  @type plan :: %{
          delete: [String.t()],
          changed: [{String.t(), String.t()}],
          unlisted: [String.t()]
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

  @doc """
  The approved list of the file at `path`: one branch on each line, as `<commit> <name>`. A blank line and a line that
  starts with `#` are no branch. `{:error, why}` names the first line that is no branch and no comment.
  """
  @spec read_approved(Path.t()) :: {:ok, [approved()]} | {:error, String.t()}
  # The Owner gives `path` on the command line of `mix conductor.prune_branches`. It is never text of a request, so
  # Sobelow's traversal finding does not apply.
  # sobelow_skip ["Traversal.FileModule"]
  def read_approved(path) do
    case File.read(path) do
      {:ok, text} -> parse_approved(text)
      {:error, reason} -> {:error, "cannot read #{path}: #{:file.format_error(reason)}"}
    end
  end

  @doc "What the delete does with the approved list `approved`, for the branches as `lists` holds them now."
  @spec plan(lists(), [approved()]) :: plan()
  def plan(lists, approved) do
    changed = for {name, commit} <- approved, why = change(lists, name, commit), do: {name, why}
    gone = Enum.map(changed, &elem(&1, 0))
    names = Enum.map(approved, &elem(&1, 0))

    %{
      delete: names |> Enum.reject(&(&1 in gone)) |> Enum.sort(),
      changed: Enum.sort(changed),
      unlisted: lists.merged -- names
    }
  end

  @doc "Deletes each branch of `names` but master: the branches whose delete failed, each with its error."
  @spec delete(String.t(), [String.t()]) :: [{String.t(), term()}]
  def delete(repo, names) do
    for name <- names,
        name != @master,
        result = GitHost.delete_branch(repo, name),
        result != :ok,
        do: {name, result}
  end

  # How an approved branch changed since the dry-run, or nil when master still contains it at the same commit.
  defp change(_lists, @master, _commit), do: "it is master"

  defp change(lists, name, commit) do
    case Map.fetch(lists.commits, name) do
      :error -> "the repo no longer has it"
      {:ok, ^commit} -> list_change(lists, name)
      {:ok, now} -> "it moved from #{commit} to #{now}"
    end
  end

  defp list_change(lists, name) do
    cond do
      name in lists.open -> "it has an open pull request now"
      name in lists.unmerged -> "master does not contain it now"
      true -> nil
    end
  end

  defp parse_approved(text) do
    result =
      text
      |> String.split("\n")
      |> Enum.map(&String.trim/1)
      |> Enum.reject(&(&1 == "" or String.starts_with?(&1, "#")))
      |> Enum.reduce_while({:ok, []}, &approved_line/2)

    with {:ok, list} <- result, do: {:ok, Enum.reverse(list)}
  end

  defp approved_line(line, {:ok, list}) do
    case String.split(line) do
      [commit, name] ->
        {:cont, {:ok, [{name, commit} | list]}}

      _other ->
        {:halt, {:error, "the approved list has a line that is no `<commit> <name>`: #{line}"}}
    end
  end

  defp lists(branches, open, dir, master) do
    lists =
      branches
      |> Enum.reject(&(&1.name == @master))
      |> Enum.sort_by(& &1.name)
      |> Enum.group_by(&list(&1, open, dir, master), & &1.name)

    Map.merge(
      %{
        master: master,
        count: length(branches),
        commits: Map.new(branches, &{&1.name, &1.commit}),
        open: [],
        merged: [],
        unmerged: []
      },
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
