defmodule Mix.Tasks.Conductor.PruneBranches do
  @shortdoc "Deletes each branch that master contains, after a dry-run (conductor#390)"
  @moduledoc """
  The one-time cleanup of conductor#390, which the operator runs in a git clone of the repo:

      mix conductor.prune_branches [--repo conductor] [--git-dir <clone>] [--delete]

  The repo is public through its push mirror, which copies every branch, so a branch of a merged Card clutters it. The
  cleanup sorts each branch of `--repo` (default `conductor`) but master, with the clone `--git-dir` (default the
  current folder), into three lists (`Conductor.Adapters.GitHost.BranchCleanup`): the branches that master contains,
  which it deletes; the branches of open pull requests, which stay; and the branches that master lacks, which stay.

  It prints the three lists. With no `--delete` it is a dry-run and deletes nothing. With `--delete` it deletes each
  branch of the first list. Each run reads the branches as they are then, so a branch that changed after the dry-run
  is sorted by its new commit, and a second run deletes nothing more.
  """
  use Mix.Task
  use Conductor.Boundaries.Declare, classify_to: Conductor.Adapters

  alias Conductor.Adapters.GitHost.BranchCleanup

  @requirements ["app.config"]

  @impl true
  def run(args) do
    {options, _rest} =
      OptionParser.parse!(args, strict: [repo: :string, git_dir: :string, delete: :boolean])

    {:ok, _apps} = Application.ensure_all_started(:req)
    repo = Keyword.get(options, :repo, "conductor")

    lists =
      case BranchCleanup.sort(repo, Keyword.get(options, :git_dir, ".")) do
        {:ok, lists} -> lists
        {:error, why} -> Mix.raise("The cleanup deleted nothing: #{inspect(why)}")
      end

    Mix.shell().info(report(repo, lists))

    if options[:delete],
      do: Mix.shell().info(deleted(lists.merged, BranchCleanup.delete(repo, lists))),
      else: Mix.shell().info("Dry run: deleted nothing. Run it with --delete to delete them.")

    :ok
  end

  defp report(repo, lists) do
    Enum.join(
      [
        "Branches of #{repo}: #{lists.count}, with master at #{lists.master}.",
        section("Deletes #{count(lists.merged)} that master contains", lists.merged),
        section("Keeps #{count(lists.open)} of an open pull request", lists.open),
        section("Keeps #{count(lists.unmerged)} that master lacks", lists.unmerged)
      ],
      "\n\n"
    )
  end

  defp section(title, []), do: title <> "."
  defp section(title, names), do: Enum.join([title <> ":" | Enum.map(names, &"- #{&1}")], "\n")

  defp count([_one]), do: "1 branch"
  defp count(names), do: "#{length(names)} branches"

  defp deleted(names, []), do: "Deleted #{count(names)}."

  defp deleted(names, failed) do
    lines = for {name, error} <- failed, do: "- #{name}: #{inspect(error)}"
    title = "Deleted #{length(names) - length(failed)} of #{count(names)}. Not deleted:"
    Enum.join([title | lines], "\n")
  end
end
