defmodule Conductor.Commands.MergeWithoutSecondCITest do
  @moduledoc """
  MergePullRequest compares the branch with master again right before the merge (conductor#777): another merge may have
  moved master since the walk, and Gitea no longer refuses a branch behind master. It drives the Gitea twin, which
  refuses no such branch.
  """

  # Not async: the test changes the app's config.
  use ExUnit.Case, async: false

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.BoardActions
  alias Conductor.Commands.MergePullRequest
  alias Conductor.Scope

  setup do
    Twin.new_org()
    BoardActions.use_git_host(Gitea)
    repo = "early-#{System.unique_integer([:positive])}"
    old = Application.fetch_env!(:conductor, :merge_without_second_ci)
    Application.put_env(:conductor, :merge_without_second_ci, [repo])
    on_exit(fn -> Application.put_env(:conductor, :merge_without_second_ci, old) end)

    card = Twin.add_card(repo)
    Twin.move(card, "Review")
    Twin.ci_on_master(repo)
    Twin.open_pull_request(card, "c0ffee1", ["lib/a.ex"])
    {:ok, %{repo: repo, card: card}}
  end

  # The merge that the walk picked, when it compared the branch with the commit `master` (nil for the newest master).
  defp merge(card, master),
    do: MergePullRequest.run(Scope.system(), %{card: card, head: "c0ffee1", master: master})

  defp merged?(card), do: Twin.pull_request(card).merged

  test "merges a branch with the newest master", %{card: card} do
    assert merge(card, nil) == :ok
    assert merged?(card)
  end

  test "merges a branch behind master that shares no code file with it", %{repo: repo, card: card} do
    Twin.move_master(card)
    Twin.master_ci(repo, "test", "success")
    assert merge(card, "master-1") == :ok
    assert merged?(card)
  end

  test "updates the branch when master changed the same file since the walk", %{
    repo: repo,
    card: card
  } do
    Twin.move_master(card)
    Twin.move_master(card, files: ["lib/a.ex"])
    Twin.master_ci(repo, "test", "success")
    assert merge(card, "master-1") == {:ok, :branch_updated}
    refute merged?(card)
  end

  test "updates the branch when the CI of master failed since the walk", %{repo: repo, card: card} do
    Twin.move_master(card)
    Twin.master_ci(repo, "test", "failure", description: "Failing after 9m")
    assert merge(card, "master-1") == {:ok, :branch_updated}
    refute merged?(card)
  end

  test "updates the branch when it fell behind master after a walk that saw the newest master", %{
    repo: repo,
    card: card
  } do
    Twin.move_master(card)
    Twin.master_ci(repo, "test", "success")
    assert merge(card, nil) == {:ok, :branch_updated}
    refute merged?(card)
  end

  test "updates the branch when the compare with master fails", %{repo: repo, card: card} do
    Twin.move_master(card)
    Twin.master_ci(repo, "test", "success")

    # The first compare tells that the branch is behind master, and the second one names the files.
    Twin.fail_after(card, :compare, 1, 500)
    assert merge(card, "master-1") == {:ok, :branch_updated}
    refute merged?(card)
  end

  test "merges nothing when the read of the pull request fails", %{card: card} do
    Twin.fail(card, :timeline, 500)
    assert {:error, "Gitea answered 500: " <> _} = merge(card, nil)
    refute merged?(card)
  end
end
