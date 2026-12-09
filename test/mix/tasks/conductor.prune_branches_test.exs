defmodule Mix.Tasks.Conductor.PruneBranchesTest do
  # dendral/conductor#390: the one-time cleanup deletes only a branch that master contains (`git merge-base
  # --is-ancestor`), never master and never the branch of an open pull request, and its dry-run deletes nothing. It
  # keeps the Rule "No branch that master lacks is deleted: unmerged work is never lost". It drives the real Gitea
  # Adapter through the Gitea twin, with a real git clone (Conductor.Adapters.GitHost.Gitea.Twin.BranchRepo).
  # Not async: the test names the Gitea module as the GitHost Adapter in the app's config, and sets the Mix shell.
  use ExUnit.Case, async: false

  import Conductor.TestGit

  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.Adapters.GitHost.Gitea.Twin.BranchRepo
  alias Mix.Tasks.Conductor.PruneBranches

  @moduletag :tmp_dir

  setup %{tmp_dir: tmp}, do: {:ok, BranchRepo.setup!(tmp)}

  test "the dry-run lists each branch that master contains and deletes nothing", repo do
    assert PruneBranches.run(["--git-dir", repo.clone]) == :ok
    output = BranchRepo.output()

    assert Enum.sort(Twin.branches("conductor")) == Enum.sort(repo.all)
    assert output =~ "Deletes 2 branches that master contains:"
    for branch <- repo.merged, do: assert(output =~ "- #{branch}\n", output)
    assert output =~ "Dry run: deleted nothing."
  end

  test "the cleanup keeps every branch that master lacks, and master", repo do
    assert PruneBranches.run(["--git-dir", repo.clone, "--delete"]) == :ok

    assert Enum.sort(Twin.branches("conductor")) == Enum.sort(["master" | repo.unmerged])
    assert BranchRepo.output() =~ "Deleted 2 branches."
  end

  test "the cleanup keeps the branch of an open pull request, though master contains it", repo do
    [open, merged] = repo.merged
    card = Twin.add_card()
    Twin.open_pull_request(card, "c0ffee1", [], branch: open)

    assert PruneBranches.run(["--git-dir", repo.clone, "--delete"]) == :ok

    branches = Twin.branches("conductor")
    assert open in branches
    refute merged in branches
    assert BranchRepo.output() =~ "Keeps 1 branch of an open pull request:\n- #{open}"
  end

  test "a branch whose commit the clone lacks stays: git cannot prove that master contains it",
       repo do
    # Gitea lists a branch at a commit that the clone never fetched.
    Twin.put_branch("conductor", "engineer/4-elsewhere", String.duplicate("4", 40))

    assert PruneBranches.run(["--git-dir", repo.clone, "--delete"]) == :ok

    assert "engineer/4-elsewhere" in Twin.branches("conductor")

    assert BranchRepo.output() =~
             ~r/Keeps 3 branches that master lacks:.*- engineer\/4-elsewhere/s
  end

  test "the cleanup fetches origin first, so it reads the master that Gitea lists", repo do
    # Another clone merges a new branch into its master and sends both to origin, after this clone fetched.
    tmp = Path.dirname(repo.clone)
    other = Path.join(tmp, "other")
    git!(tmp, ["clone", "--quiet", Path.join(tmp, "origin.git"), other])
    git!(other, ["checkout", "--quiet", "-b", "engineer/5-new"])
    File.write!(Path.join(other, "five.txt"), "five\n")
    commit = commit!(other, "five")
    git!(other, ["checkout", "--quiet", "master"])
    git!(other, ["merge", "--quiet", "--no-ff", "-m", "merge five", "engineer/5-new"])
    git!(other, ["push", "--quiet", "--all", "origin"])
    Twin.put_branch("conductor", "master", git!(other, ["rev-parse", "HEAD"]))
    Twin.put_branch("conductor", "engineer/5-new", commit)

    assert PruneBranches.run(["--git-dir", repo.clone, "--delete"]) == :ok

    refute "engineer/5-new" in Twin.branches("conductor")
    assert BranchRepo.output() =~ "Deleted 3 branches."
  end
end
