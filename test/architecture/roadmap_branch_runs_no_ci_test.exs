defmodule Conductor.Architecture.RoadmapBranchRunsNoCITest do
  @moduledoc """
  A redraw of the roadmap graph writes on its own branch (conductor#161). No CI workflow runs on a push to that branch,
  so a redraw costs no CI run: a workflow of `.gitea/workflows` that names a push among its triggers names `master` as
  its only branch. The full Secret Scan runs on each push to master (conductor#376).
  """
  use ExUnit.Case, async: true

  test "no CI workflow runs on a push to a branch other than master" do
    workflows = Path.wildcard(".gitea/workflows/*.{yml,yaml}")
    assert workflows != []

    for path <- workflows do
      triggers = path |> YamlElixir.read_from_file!() |> Map.fetch!("on")

      refute other_branch_push?(triggers),
             "#{path} runs on a push to a branch other than master: #{inspect(triggers)}"
    end
  end

  test "the check finds a push to every branch, and lets a push to master pass" do
    assert other_branch_push?(%{"push" => nil})
    assert other_branch_push?(%{"push" => %{"branches" => ["master", "roadmap-graph"]}})
    assert other_branch_push?(%{"push" => %{"tags" => ["v*"]}})
    refute other_branch_push?(%{"push" => %{"branches" => ["master"]}})
    refute other_branch_push?(%{"pull_request" => %{"branches" => ["master"]}})
  end

  defp other_branch_push?(triggers) when is_map(triggers) do
    case Map.fetch(triggers, "push") do
      :error -> false
      {:ok, %{"branches" => ["master"]} = push} -> Map.keys(push) != ["branches"]
      {:ok, _} -> true
    end
  end
end
