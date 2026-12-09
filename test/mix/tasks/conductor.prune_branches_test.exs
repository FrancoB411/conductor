defmodule Mix.Tasks.Conductor.PruneBranchesTest do
  # dendral/conductor#390: the one-time cleanup deletes only a branch of the approved list that master still contains
  # (`git merge-base --is-ancestor`) at the same commit, never master and never the branch of an open pull request,
  # and its dry-run deletes nothing. Each other branch stays, and the run names it. It keeps the Rule "No branch that
  # master lacks is deleted: unmerged work is never lost". It drives the real Gitea Adapter through the Gitea twin,
  # with a real git clone (Conductor.Adapters.GitHost.Gitea.Twin.BranchRepo).
  # Not async: the test names the Gitea module as the GitHost Adapter in the app's config, and sets the Mix shell.
  use ExUnit.Case, async: false

  import Conductor.TestGit

  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.Adapters.GitHost.Gitea.Twin.BranchRepo
  alias Mix.Tasks.Conductor.PruneBranches
  alias Mix.Tasks.Conductor.PruneBranches.BranchCleanup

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

  test "a delete with no approved list deletes nothing", repo do
    assert_raise Mix.Error, ~r/--delete needs --approved/, fn ->
      PruneBranches.run(["--git-dir", repo.clone, "--delete"])
    end

    assert Enum.sort(Twin.branches("conductor")) == Enum.sort(repo.all)
  end

  test "the cleanup deletes the approved list, and keeps every branch that master lacks, and master",
       repo do
    approved = BranchRepo.approve!(repo, repo.merged)
    assert prune(repo, approved) == :ok

    assert Enum.sort(Twin.branches("conductor")) == Enum.sort(["master" | repo.unmerged])
    assert BranchRepo.output() =~ "Deleted 2 branches."
  end

  test "an approved branch that moved since the dry-run stays, and the run names it", repo do
    [moved, kept] = repo.merged
    approved = BranchRepo.approve!(repo, repo.merged)

    # Someone points the branch at master: master still contains it, but it is no longer the approved commit.
    Twin.put_branch("conductor", moved, repo.commits["master"])

    assert prune(repo, approved) == :ok

    branches = Twin.branches("conductor")
    assert moved in branches
    refute kept in branches
    output = BranchRepo.output()
    assert output =~ "Keeps 1 branch of the approved list that changed since the dry-run:"

    assert output =~
             "- #{moved}: it moved from #{repo.commits[moved]} to #{repo.commits["master"]}"
  end

  test "a branch that master contains but the approved list lacks stays, and the run names it",
       repo do
    [unlisted, listed] = repo.merged
    approved = BranchRepo.approve!(repo, [listed])

    assert prune(repo, approved) == :ok

    assert unlisted in Twin.branches("conductor")
    refute listed in Twin.branches("conductor")

    assert BranchRepo.output() =~
             "Keeps 1 branch that master contains but the approved list lacks:\n- #{unlisted}"
  end

  test "an approved branch with an open pull request now stays, and the run names it", repo do
    [open, merged] = repo.merged
    approved = BranchRepo.approve!(repo, repo.merged)
    card = Twin.add_card()
    Twin.open_pull_request(card, "c0ffee1", [], branch: open)

    assert prune(repo, approved) == :ok

    branches = Twin.branches("conductor")
    assert open in branches
    refute merged in branches
    output = BranchRepo.output()
    assert output =~ "Keeps 1 branch of an open pull request:\n- #{open}"
    assert output =~ "- #{open}: it has an open pull request now"
  end

  test "an approved branch that master lacks stays: no unmerged work is lost", repo do
    # A wrong approved list names every branch; only those that master contains go.
    approved = BranchRepo.approve!(repo, repo.merged ++ repo.unmerged)

    assert prune(repo, approved) == :ok

    assert Enum.sort(Twin.branches("conductor")) == Enum.sort(["master" | repo.unmerged])
    output = BranchRepo.output()

    for branch <- repo.unmerged,
        do: assert(output =~ "- #{branch}: master does not contain it now", output)
  end

  test "a branch whose commit the clone lacks stays: git cannot prove that master contains it",
       repo do
    # Gitea lists a branch at a commit that the clone never fetched, and the approved list names it.
    {name, commit} = {"engineer/4-elsewhere", String.duplicate("4", 40)}
    Twin.put_branch("conductor", name, commit)
    approved = BranchRepo.approve!(repo, [{name, commit} | repo.merged])

    assert prune(repo, approved) == :ok

    assert name in Twin.branches("conductor")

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
    approved = BranchRepo.approve!(repo, [{"engineer/5-new", commit} | repo.merged])

    assert prune(repo, approved) == :ok

    refute "engineer/5-new" in Twin.branches("conductor")
    assert BranchRepo.output() =~ "Deleted 3 branches."
  end

  test "an approved list that names master or a branch the repo lacks keeps master, and the run names each",
       repo do
    gone = {"engineer/9-gone", String.duplicate("9", 40)}
    approved = BranchRepo.approve!(repo, ["master", gone | repo.merged])

    assert prune(repo, approved) == :ok

    assert Enum.sort(Twin.branches("conductor")) == Enum.sort(["master" | repo.unmerged])
    output = BranchRepo.output()
    assert output =~ "- master: it is master"
    assert output =~ "- engineer/9-gone: the repo no longer has it"
  end

  test "a branch whose delete Gitea refuses stays, and the run names it with the error", repo do
    # The plan deletes in name order, so the one fault meets the first name.
    [refused, deleted] = Enum.sort(repo.merged)
    approved = BranchRepo.approve!(repo, repo.merged)
    Twin.fail("conductor#1", :delete_branch, 500)

    assert prune(repo, approved) == :ok

    output = BranchRepo.output()
    assert output =~ "Deleted 1 of 2 branches. Not deleted:\n- #{refused}:"
    assert refused in Twin.branches("conductor")
    refute deleted in Twin.branches("conductor")
  end

  test "an approved list that the run cannot read deletes nothing", repo do
    missing = Path.join(Path.dirname(repo.clone), "none.txt")

    assert_raise Mix.Error, ~r/cannot read .*none\.txt/, fn -> prune(repo, missing) end

    bad = BranchRepo.approve!(repo, [{"engineer/1-done", "two words"}])
    assert_raise Mix.Error, ~r/no `<commit> <name>`/, fn -> prune(repo, bad) end

    assert Enum.sort(Twin.branches("conductor")) == Enum.sort(repo.all)
  end

  test "a repo with no master deletes nothing: the run cannot tell what master contains", repo do
    approved = BranchRepo.approve!(repo, repo.merged)
    Twin.remove_branch("conductor", "master")

    assert_raise Mix.Error, ~r/the repo has no branch master/, fn -> prune(repo, approved) end

    assert Enum.sort(Twin.branches("conductor")) == Enum.sort(repo.merged ++ repo.unmerged)
  end

  test "the approved list of conductor#390 reads as the 153 approved branches, and names no kept branch" do
    assert {:ok, approved} = BranchCleanup.read_approved("priv/branch_cleanup/conductor-390.txt")
    assert length(approved) == 153
    names = Enum.map(approved, &elem(&1, 0))
    assert names == Enum.uniq(names)

    kept = ~w(master docs/86-name-each-card engineer/46-screenshots roadmap-graph)
    assert Enum.filter(names, &(&1 in kept)) == []
    for {_name, commit} <- approved, do: assert(commit =~ ~r/\A[0-9a-f]{40}\z/)
  end

  defp prune(repo, approved),
    do: PruneBranches.run(["--git-dir", repo.clone, "--approved", approved, "--delete"])
end
