defmodule Conductor.Core.Events.BuildQueueTest do
  @moduledoc """
  The merge queue of each repo (conductor#548; lib/conductor/core/events/build_queue.ex): which Cards wait in
  it, in which order, and when a Card holds its repo's turn. The scenarios of card 548 cover the updates themselves.
  Also which Cards wait for an Engineer again after its session ended, and the crash bound (conductor#654).
  """

  use ExUnit.Case, async: true

  doctest Conductor.Core.Events.BuildQueue

  alias Conductor.Core.Events.BuildQueue
  alias Conductor.Core.Facts.PullRequest
  alias Conductor.Core.Lifecycle.Checks.CIEnded
  alias Conductor.Core.Lifecycle.Checks.CIGreen
  alias Conductor.Core.Lifecycle.Checks.CodeReviewPassed
  alias Conductor.Core.Lifecycle.Checks.CommentAnswered
  alias Conductor.Core.Lifecycle.Checks.MasterCurrent
  alias Conductor.Core.Lifecycle.Checks.Reversible
  alias Conductor.Core.Lifecycle.Checks.ReviewNotFailed

  # conductor#654: a Card whose Engineer ended waits again, unless its Engineer keeps dying soon after each start.
  describe "waiting/3" do
    test "a Card waits when its newest session ran and ended, or none started; a start no Fact saw still starts" do
      starts = %{"c#2" => [start(7, 0)], "c#3" => [start(8, 0)], "c#4" => [start(9, 0, :waiting)]}

      assert BuildQueue.waiting(["c#1", "c#2", "c#3"], starts, MapSet.new([7])) ==
               %{waiting: ["c#1", "c#2"], ends: %{"c#2" => "7"}, dying: []}
    end

    test "after 3 ends within 30 minutes of their starts, the fourth end gets no start: the Card is dying" do
      # Each start comes 10 minutes after the one before: each session ended within 30 minutes of its start.
      four = for n <- 1..4, do: start(n, n * 600)
      assert %{waiting: [], dying: ["c#1"]} = waiting_of(four)

      # Three ends are not yet past the bound: the third end gets its start.
      assert %{waiting: ["c#1"], ends: %{"c#1" => "3"}, dying: []} =
               waiting_of(Enum.take(four, 3))
    end

    test "Boundaries: an end 30 minutes after its start is quick; 1 second more is not" do
      quick = [start(1, 0), start(2, 1801), start(3, 3602), start(4, 5403)]
      assert %{dying: ["c#1"]} = waiting_of(quick)

      slow = [start(1, 0), start(2, 1802), start(3, 3603), start(4, 5404)]
      assert %{waiting: ["c#1"], dying: []} = waiting_of(slow)
    end

    test "a restart by the TechLead begins the count again" do
      starts = [
        start(1, 0),
        start(2, 60),
        %{start(3, 120) | command: "restart_engineer"},
        start(4, 180)
      ]

      assert %{waiting: ["c#1"], dying: []} = waiting_of(starts)

      assert %{dying: ["c#1"]} =
               waiting_of(starts ++ [start(5, 240), start(6, 300), start(7, 360)])
    end
  end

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
            {:build, CommentAnswered, pull("up-1", ci: "success"), %{}},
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

  @t0 ~U[2026-12-21 06:00:00Z]

  # A start of the Engineer of a Card, queued `seconds` after @t0, that ran one second later.
  defp start(id, seconds, state \\ :ran) do
    queued = DateTime.add(@t0, seconds)

    %{
      id: id,
      command: "start_engineer",
      state: state,
      queued_at: queued,
      ran_at: if(state == :ran, do: DateTime.add(queued, 1))
    }
  end

  # The queue of one Card in Build with `starts`, whose newest session an `Engineers` Fact saw.
  defp waiting_of(starts),
    do:
      BuildQueue.waiting(["c#1"], %{"c#1" => starts}, MapSet.new(for %{id: id} <- starts, do: id))
end
