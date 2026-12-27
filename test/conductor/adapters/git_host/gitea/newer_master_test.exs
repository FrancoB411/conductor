defmodule Conductor.Adapters.GitHost.Gitea.NewerMasterTest do
  @moduledoc """
  The Gitea Adapter reads what master and a branch changed since the branch last held master, and the CI result of the
  commits of master (conductor#777). It drives the Gitea twin. No recording holds the files of a compare or the commits
  of master: an Engineer holds no Gitea token. The Gitea tool of a session showed the form of both on Sun 2026-12-27. An
  answer of another form gives `:unknown` files or no CI result, which keeps the second CI run.
  """

  use ExUnit.Case, async: true

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.Core.SecondCI

  doctest SecondCI

  setup do
    Twin.new_org()
    repo = "repo-#{System.unique_integer([:positive])}"
    card = Twin.add_card(repo)
    Twin.ci_on_master(repo)
    Twin.open_pull_request(card, "c0ffee1", ["lib/a.ex"])
    {:ok, %{repo: repo, card: card}}
  end

  defp newer_master(repo, card) do
    {:ok, pull} = Gitea.pull_request(card)
    Gitea.newer_master(card, pull.number, pull.head, Twin.master(repo))
  end

  # The twin also lists the commit of the branch that each commit of master merged, with a file that no answer may hold.
  test "names the files of the branch and of each commit of master that it lacks", %{
    repo: repo,
    card: card
  } do
    Twin.move_master(card, files: ["lib/b.ex", "mix.exs"])
    Twin.move_master(card, files: ["lib/b.ex", "lib/c.ex"])
    Twin.master_ci(repo, "test", "pending")

    assert newer_master(repo, card) ==
             {:ok,
              %{
                changed: ["lib/a.ex"],
                gained: ["lib/b.ex", "lib/c.ex", "mix.exs"],
                master_ci: "pending"
              }}
  end

  test "a renamed file counts with its old and its new path", %{repo: repo, card: card} do
    Twin.open_pull_request(card, "c0ffee2", [{"lib/old.ex", "lib/new.ex"}])
    Twin.move_master(card)
    assert {:ok, %{changed: ["lib/new.ex", "lib/old.ex"]}} = newer_master(repo, card)
  end

  test "a commit of master with no list of files gives :unknown files", %{repo: repo, card: card} do
    Twin.move_master(card, files: ["lib/b.ex"])
    Twin.move_master(card, files: nil)
    Twin.master_ci(repo, "test", "success")
    assert {:ok, %{gained: :unknown} = read} = newer_master(repo, card)
    assert SecondCI.needed?(read)
  end

  test "a compare that names fewer commits than it counts gives :unknown files", %{
    repo: repo,
    card: card
  } do
    # The branch holds the newest master, so the compare names no commit.
    assert {:ok, %{gained: :unknown}} = newer_master(repo, card)
  end

  test "a read that fails gives its error", %{repo: repo, card: card} do
    Twin.move_master(card)

    {:ok, pull} = Gitea.pull_request(card)

    for route <- [:pull_files, :compare, :contents, :status] do
      Twin.fail(card, route, 500)

      assert {:error, "Gitea answered 500: " <> _} =
               Gitea.newer_master(card, pull.number, pull.head, Twin.master(repo))
    end
  end

  test "the commits of master go back to the newest green one, each with its Card", %{
    repo: repo,
    card: card
  } do
    Twin.move_master(card, from: "#{repo}#41")
    Twin.master_ci(repo, "test", "success")
    Twin.move_master(card, from: "#{repo}#42")
    Twin.master_ci(repo, "test", "success")
    Twin.move_master(card)
    Twin.master_ci(repo, "test", "failure", description: "Canceled after 22s")
    Twin.move_master(card, from: "#{repo}#43")
    Twin.master_ci(repo, "test", "failure", description: "Failing after 9m")
    Twin.move_master(card, from: "#{repo}#44")

    # A job of a workflow that runs at a push only, such as the publish to GitHub, is no CI of master.
    Twin.master_ci(repo, "test", "pending")
    Twin.move_master(card, from: "#{repo}#45")

    assert Gitea.master_commits(repo) ==
             {:ok,
              [
                %{sha: "master-6", ci: nil, failed: [], card: "#{repo}#45"},
                %{sha: "master-5", ci: "pending", failed: [], card: "#{repo}#44"},
                %{
                  sha: "master-4",
                  ci: "failure",
                  failed: ["PR QA / test (push)"],
                  card: "#{repo}#43"
                },
                %{sha: "master-3", ci: nil, failed: [], card: nil},
                %{sha: "master-2", ci: "success", failed: [], card: "#{repo}#42"}
              ]}
  end

  test "master with no green commit gives its newest 20 commits", %{repo: repo, card: card} do
    for _commit <- 1..25, do: Twin.move_master(card)
    assert {:ok, commits} = Gitea.master_commits(repo)
    assert length(commits) == 20
    assert hd(commits).sha == "master-25"
  end

  test "a failed read of master gives its error", %{repo: repo, card: card} do
    for route <- [:commits, :contents, :status] do
      Twin.fail(card, route, 500)
      assert {:error, "Gitea answered 500: " <> _} = Gitea.master_commits(repo)
    end
  end
end
