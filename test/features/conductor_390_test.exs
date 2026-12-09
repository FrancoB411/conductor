defmodule Conductor.Features.Conductor390Test do
  # dendral/conductor#390: the one-time cleanup deletes each branch that master contains, and keeps each branch that
  # master lacks and lists it for the Owner. The steps run the real task (`mix conductor.prune_branches`) with the real
  # Gitea Adapter through the Gitea twin, and a real git clone in a temporary folder proves which branch master
  # contains (Conductor.Adapters.GitHost.Gitea.Twin.BranchRepo). The first scenario of the Card, Gitea's delete at a
  # merge, is a repo setting, so the TechLead checks it live.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the steps name the Gitea module as the GitHost Adapter in the app's config, and set the Mix shell.
  use Cabbage.Feature, async: false, file: "conductor-390.feature"

  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.Adapters.GitHost.Gitea.Twin.BranchRepo
  alias Mix.Tasks.Conductor.PruneBranches

  @moduletag :tmp_dir

  # Scenario: The branches already merged

  defgiven ~r/^the branches of dendral\/conductor that master already contains\z/,
           _,
           %{tmp_dir: tmp} do
    {:ok, BranchRepo.setup!(tmp)}
  end

  # The Owner approves the list of the dry-run, and the run deletes that list.
  defwhen ~r/^the one-time cleanup runs\z/, _, %{clone: clone, merged: merged} = repo do
    assert PruneBranches.run(["--git-dir", clone]) == :ok
    BranchRepo.output()
    approved = BranchRepo.approve!(repo, merged)
    assert PruneBranches.run(["--git-dir", clone, "--approved", approved, "--delete"]) == :ok
    {:ok, %{output: BranchRepo.output()}}
  end

  defthen ~r/^each of them is deleted\z/, _, %{merged: merged} do
    branches = Twin.branches("conductor")
    for branch <- merged, do: refute(branch in branches, branch)
  end

  defthen ~r/^each branch that master does not contain stays, and the PR body lists it for the Owner\z/,
          _,
          %{unmerged: unmerged, output: output} do
    branches = Twin.branches("conductor")
    assert "master" in branches
    assert output =~ "Keeps 2 branches that master lacks:"

    for branch <- unmerged do
      assert branch in branches, branch
      assert output =~ ~r/^- #{Regex.escape(branch)}(?:\n|\z)/m, output
    end
  end
end
