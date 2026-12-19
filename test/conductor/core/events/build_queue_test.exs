defmodule Conductor.Core.Events.BuildQueueTest do
  @moduledoc """
  The merge queue of each repo (conductor#548; lib/conductor/core/events/build_queue.ex): which Cards wait in
  it, in which order, and when a Card holds its repo's turn. The scenarios of card 548 cover the updates themselves.
  """

  use ExUnit.Case, async: true

  doctest Conductor.Core.Events.BuildQueue

  alias Conductor.Core.Events.BuildQueue
  alias Conductor.Core.Facts.PullRequest
  alias Conductor.Core.Lifecycle.Checks.CIEnded
  alias Conductor.Core.Lifecycle.Checks.CIGreen
  alias Conductor.Core.Lifecycle.Checks.CodeReviewPassed
  alias Conductor.Core.Lifecycle.Checks.MasterCurrent
  alias Conductor.Core.Lifecycle.Checks.Reversible
  alias Conductor.Core.Lifecycle.Checks.ReviewNotFailed

  describe "merging/3" do
    test "each repo holds its Cards that stop at MasterCurrent, in the Board order, each with its head and master" do
      cards = %{
        "c#1" => behind("aa"),
        "c#2" => behind("bb"),
        "d#7" => behind("cc"),
        "c#3" => %{walk: %{stage: :build, check: CIEnded}, facts: %{pull_request: pull("dd")}},
        "c#4" => %{walk: %{stage: :build}, facts: %{}}
      }

      assert BuildQueue.merging(cards, ["c#2", "c#3", "d#7", "c#1", "c#4", "c#5"], %{}) == [
               %{
                 repo: "c",
                 held: false,
                 order: [
                   %{card: "c#2", head: "bb", master: "master-2"},
                   %{card: "c#1", head: "aa", master: "master-2"}
                 ]
               },
               %{repo: "d", held: false, order: [%{card: "d#7", head: "cc", master: "master-2"}]}
             ]
    end

    test "a Card of the Review column that falls behind master comes first, as the Build order never names it" do
      in_review = fn head -> put_in(behind(head), [:facts, :column], "Review") end
      cards = %{"c#1" => behind("aa"), "c#9" => in_review.("bb"), "c#5" => in_review.("cc")}

      assert [%{repo: "c", order: [%{card: "c#5"}, %{card: "c#9"}, %{card: "c#1"}]}] =
               BuildQueue.merging(cards, ["c#1"], %{})
    end

    test "a Card holds its repo's turn while Conductor updated it and its new commit waits on CI or the merge" do
      cards = %{"c#1" => behind("aa"), "c#2" => turn(:build, CIEnded, pull("up-1"))}
      updated = %{"c#2" => :ran}

      assert [%{repo: "c", held: true}] = BuildQueue.merging(cards, ["c#2", "c#1"], updated)

      in_review =
        Map.put(cards, "c#2", turn(:review, CodeReviewPassed, pull("up-1", ci: "success")))

      assert [%{held: true}] = BuildQueue.merging(in_review, ["c#1"], updated)

      # With no kept update, no Card holds the turn.
      assert [%{held: false}] = BuildQueue.merging(cards, ["c#2", "c#1"], %{})
    end

    test "a Card gives up its turn when its CI is red, master moves, it merges, or it waits on a person" do
      updated = %{"c#2" => :ran}

      for {stage, check, pull_request, facts} <- [
            {:build, CIGreen, pull("up-1", ci: "failure"), %{}},
            {:build, MasterCurrent, pull("up-1", behind: "master-2"), %{}},
            {:done, nil, pull("up-1", merged: true), %{}},
            {:review, Reversible, pull("up-1", ci: "success"), %{}},
            {:build, ReviewNotFailed, pull("up-1", ci: "success"), %{}},
            {:review, CodeReviewPassed, pull("up-1", ci: "success"),
             %{code_review: %{commit: "up-1", verdict: "stop"}}}
          ] do
        entry = turn(stage, check, pull_request)
        cards = %{"c#1" => behind("aa"), "c#2" => %{entry | facts: Map.merge(entry.facts, facts)}}

        assert [%{repo: "c", held: false} | _] = BuildQueue.merging(cards, ["c#1"], updated),
               inspect({stage, check})
      end
    end
  end

  # A green Card whose branch is behind master at `head`: its walk stops at MasterCurrent.
  defp behind(head),
    do: turn(:build, MasterCurrent, pull(head, ci: "success", behind: "master-2"))

  defp turn(stage, check, pull_request),
    do: %{walk: %{stage: stage, check: check}, facts: %{pull_request: pull_request}}

  defp pull(head, fields \\ []),
    do: struct!(%PullRequest{card: "c#0", number: 5, head: head}, fields)
end
