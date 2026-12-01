defmodule Conductor.Core.Facts.FailedCommitsTest do
  @moduledoc "FailedCommits holds each commit of a pull request on which CI failed, once (lib/conductor/core/facts/failed_commits.ex)."

  use ExUnit.Case, async: true

  alias Conductor.Core.Facts.FailedCommits
  alias Conductor.Core.Facts.PullRequest

  defp pull(head, ci, number \\ 1),
    do: %PullRequest{card: "c#1", number: number, head: head, ci: ci}

  test "a failed commit read on many reconciles counts once" do
    failed =
      Enum.reduce(1..5, nil, fn _tick, failed ->
        FailedCommits.record(failed, pull("a", "failure"))
      end)

    assert failed == %FailedCommits{number: 1, heads: ["a"]}
  end

  test "each failed commit adds its head, oldest first; an error counts as a failure" do
    failed =
      [pull("a", "failure"), pull("b", "pending"), pull("b", "error"), pull("c", "success")]
      |> Enum.reduce(nil, &FailedCommits.record(&2, &1))

    assert failed.heads == ["a", "b"]
  end

  test "a pending, passed or missing CI adds nothing" do
    for ci <- ["pending", "success", "", nil] do
      assert FailedCommits.record(nil, pull("a", ci)).heads == [], inspect(ci)
    end
  end

  test "a new pull request starts the list again" do
    failed = FailedCommits.record(nil, pull("a", "failure", 1))

    assert FailedCommits.record(failed, pull("b", "pending", 2)) == %FailedCommits{
             number: 2,
             heads: []
           }
  end
end
