defmodule Conductor.Core.Facts.FailedCommitsTest do
  @moduledoc """
  Keeps the rule "The failed commits of a pull request come from its commit statuses on Gitea" (conductor#544):
  FailedCommits takes the list that the `PullRequest` Fact read from Gitea, and never adds to an earlier list
  (lib/conductor/core/facts/failed_commits.ex).
  """

  use ExUnit.Case, async: true

  alias Conductor.Core.Facts.FailedCommits
  alias Conductor.Core.Facts.PullRequest

  # A read of pull request `number` at `head`. `failed` is the list that the GitHost read from the commit statuses:
  # nil while CI on `head` is green or runs.
  defp pull(head, ci, failed, number \\ 1),
    do: %PullRequest{card: "c#1", number: number, head: head, ci: ci, failed: failed}

  test "an empty start takes each failed commit that Gitea gives, oldest first" do
    assert FailedCommits.record(nil, pull("b", "failure", ["a", "b"])) ==
             %FailedCommits{number: 1, heads: ["a", "b"]}
  end

  test "the list of Gitea replaces the earlier list, and adds nothing to it" do
    earlier = %FailedCommits{number: 1, heads: ["a", "x"]}

    assert FailedCommits.record(earlier, pull("b", "failure", ["a", "b"])).heads == ["a", "b"]
  end

  test "a failed commit read on many reconciles counts once" do
    failed =
      Enum.reduce(1..5, nil, fn _tick, failed ->
        FailedCommits.record(failed, pull("a", "failure", ["a"]))
      end)

    assert failed == %FailedCommits{number: 1, heads: ["a"]}
  end

  test "a read with no list holds the list of the same pull request" do
    earlier = %FailedCommits{number: 1, heads: ["a"]}

    for ci <- ["pending", "success", "", nil] do
      assert FailedCommits.record(earlier, pull("b", ci, nil)) == earlier, inspect(ci)
    end
  end

  test "a red CI with no list from the GitHost adds nothing: the newest commit alone is no source" do
    assert FailedCommits.record(nil, pull("a", "failure", nil)).heads == []
  end

  test "a new pull request starts the list again" do
    failed = FailedCommits.record(nil, pull("a", "failure", ["a"], 1))

    assert FailedCommits.record(failed, pull("b", "pending", nil, 2)) == %FailedCommits{
             number: 2,
             heads: []
           }
  end
end
