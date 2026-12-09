defmodule Mix.Tasks.Conductor.PruneBranches do
  @shortdoc "Deletes each branch that master contains, after a dry-run (conductor#390)"
  @moduledoc """
  The one-time cleanup of conductor#390, which the operator runs in a git clone of the repo:

      mix conductor.prune_branches [--repo conductor] [--git-dir <clone>] [--approved <file>] [--delete]

  The repo is public through its push mirror, which copies every branch, so a branch of a merged Card clutters it. The
  cleanup sorts each branch of `--repo` (default `conductor`) but master, with the clone `--git-dir` (default the
  current folder), into three lists (`Mix.Tasks.Conductor.PruneBranches.BranchCleanup`): the branches that master contains,
  the branches of open pull requests, and the branches that master lacks. It prints the three lists.

  With no `--delete` it is a dry-run and deletes nothing. The Owner approves the list of the branches that master
  contains, and the approved list goes into a file, each branch as `<commit> <name>`
  (`priv/branch_cleanup/conductor-390.txt` for conductor#390). With `--approved <file>` the run also prints its plan:
  the approved branches that it deletes, each approved branch that changed since the dry-run, and each branch that
  master contains but the list lacks. It deletes only with `--delete`, and `--delete` needs `--approved`: it deletes
  only an approved branch that master still contains at the same commit. Each other branch stays, and the run names it.
  A second run deletes nothing more.
  """
  use Mix.Task
  use Conductor.Boundaries.Declare, classify_to: Conductor.Adapters

  alias Mix.Tasks.Conductor.PruneBranches.BranchCleanup

  @requirements ["app.config"]

  @impl true
  def run(args) do
    {options, _rest} =
      OptionParser.parse!(args,
        strict: [repo: :string, git_dir: :string, approved: :string, delete: :boolean]
      )

    if options[:delete] && !options[:approved],
      do: Mix.raise("The cleanup deleted nothing: --delete needs --approved <file>.")

    {:ok, _apps} = Application.ensure_all_started(:req)
    repo = Keyword.get(options, :repo, "conductor")
    lists = ok!(BranchCleanup.sort(repo, Keyword.get(options, :git_dir, ".")))
    Mix.shell().info(report(repo, lists))
    plan = plan(lists, options[:approved])
    Mix.shell().info(finish(repo, plan, options[:delete]))
    :ok
  end

  # The plan of the approved list at `path`, printed, or nil with no list.
  defp plan(_lists, nil), do: nil

  defp plan(lists, path) do
    plan = BranchCleanup.plan(lists, ok!(BranchCleanup.read_approved(path)))
    Mix.shell().info(plan_report(plan))
    plan
  end

  defp finish(repo, plan, true), do: deleted(plan.delete, BranchCleanup.delete(repo, plan.delete))

  defp finish(_repo, _plan, _dry_run),
    do: "Dry run: deleted nothing. Run it with --approved <file> --delete to delete."

  defp ok!({:ok, value}), do: value
  defp ok!({:error, why}), do: Mix.raise("The cleanup deleted nothing: #{inspect(why)}")

  defp plan_report(plan) do
    changed = for {name, why} <- plan.changed, do: "#{name}: #{why}"

    Enum.join(
      [
        section("The plan deletes #{count(plan.delete)} of the approved list", plan.delete),
        section(
          "Keeps #{count(changed)} of the approved list that changed since the dry-run",
          changed
        ),
        section(
          "Keeps #{count(plan.unlisted)} that master contains but the approved list lacks",
          plan.unlisted
        )
      ],
      "\n\n"
    )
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
