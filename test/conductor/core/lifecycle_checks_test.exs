defmodule Conductor.Core.LifecycleChecksTest do
  @moduledoc """
  The walk runs the Checks that only read Facts before those that wait on outside work, and `Lifecycle.ran/2` gives
  each Check the walk ran, which `ChecksRan` posts (lib/conductor/core/lifecycle.ex,
  lib/conductor/core/events/checks_ran.ex; conductor#54).
  """

  use ExUnit.Case, async: true

  alias Conductor.Core.Epic
  alias Conductor.Core.Events
  alias Conductor.Core.Events.ChecksRan
  alias Conductor.Core.Events.EpicMet
  alias Conductor.Core.Facts.Card
  alias Conductor.Core.Facts.Epic, as: EpicFact
  alias Conductor.Core.Facts.PullRequest
  alias Conductor.Core.Facts.RequiredChecks
  alias Conductor.Core.Lifecycle
  alias Conductor.Core.Lifecycle.Checks.CIEnded
  alias Conductor.Core.Lifecycle.Checks.CIGreen
  alias Conductor.Core.Lifecycle.Checks.CodeReviewPassed
  alias Conductor.Core.Lifecycle.Checks.CommentAnswered
  alias Conductor.Core.Lifecycle.Checks.CommitMatches
  alias Conductor.Core.Lifecycle.Checks.EpicTestMatchesFeature
  alias Conductor.Core.Lifecycle.Checks.MasterCurrent
  alias Conductor.Core.Lifecycle.Checks.MovedIntoBuild
  alias Conductor.Core.Lifecycle.Checks.NoBlockers
  alias Conductor.Core.Lifecycle.Checks.NoConflicts
  alias Conductor.Core.Lifecycle.Checks.NoShortcuts
  alias Conductor.Core.Lifecycle.Checks.NotDraft
  alias Conductor.Core.Lifecycle.Checks.PullRequestMerged
  alias Conductor.Core.Lifecycle.Checks.PullRequestOpen
  alias Conductor.Core.Lifecycle.Checks.RequiredChecksReported
  alias Conductor.Core.Lifecycle.Checks.Reversible
  alias Conductor.Core.Lifecycle.Checks.ReviewNotFailed
  alias Conductor.Core.Lifecycle.Checks.Shipped
  alias Conductor.Core.Lifecycle.CheckTemplate
  alias Conductor.Core.Lifecycle.ValidSpec

  # The Owner's approval: the Owner moved the Card out of Draft, so MovedIntoBuild passes (conductor#560).
  @approved %Card{card: "c#1"}

  @red %{
    column: "Build",
    approved: @approved,
    pull_request: %PullRequest{
      card: "c#1",
      number: 1,
      head: "abc",
      ci: "failure",
      ci_commit: "abc"
    }
  }

  defp results(facts), do: "c#1" |> ValidSpec.walk(facts, %{}) |> elem(1)

  test "the Checks that wait on outside work are the code review, a Comment and the two of a merge" do
    outside =
      for check <- [CodeReviewPassed, CommentAnswered, PullRequestMerged, Reversible],
          do: check.outside_work?()

    reads =
      for check <- [
            MovedIntoBuild,
            NoBlockers,
            PullRequestOpen,
            NotDraft,
            CommitMatches,
            NoConflicts,
            RequiredChecksReported,
            ReviewNotFailed,
            EpicTestMatchesFeature,
            CIEnded,
            CIGreen
          ],
          do: check.outside_work?()

    assert Enum.all?(outside)
    refute Enum.any?(reads)
  end

  test "the walk runs the Checks that only read Facts first, and keeps the order inside each group" do
    assert CheckTemplate.order([CodeReviewPassed, CIGreen, PullRequestMerged, CIEnded]) ==
             [CIGreen, CIEnded, CodeReviewPassed, PullRequestMerged]
  end

  test "ran/2 gives each Check the walk ran after DraftToBuild, up to the first that does not pass" do
    # NoBlockers is a Check of DraftToBuild too, which has no commit, so the list leaves it out (conductor#122).
    assert Lifecycle.ran(@red, results(@red)) == [
             {PullRequestOpen, :pass},
             {NotDraft, :pass},
             {CommitMatches, :pass},
             {NoConflicts, :pass},
             {ReviewNotFailed, :pass},
             {EpicTestMatchesFeature, :pass},
             {RequiredChecksReported, :pass},
             {CIEnded, :pass},
             {CIGreen, :fail}
           ]

    # A green CI walks on to the code review, before MasterCurrent (conductor#630). A Card that lists no shortcut tag
    # passes NoShortcuts (conductor#198), and a Card of no Epic passes EpicTestMatchesFeature (conductor#201).
    green = put_in(@red.pull_request.ci, "success")
    green = Map.put(green, :card, %Card{card: "c#1", labels: []})

    assert Lifecycle.ran(green, results(green)) == [
             {PullRequestOpen, :pass},
             {NotDraft, :pass},
             {CommitMatches, :pass},
             {NoConflicts, :pass},
             {ReviewNotFailed, :pass},
             {EpicTestMatchesFeature, :pass},
             {RequiredChecksReported, :pass},
             {CIEnded, :pass},
             {CIGreen, :pass},
             {NoShortcuts, :pass},
             {CodeReviewPassed, :wait}
           ]
  end

  test "ran/2 gives no Check for a Card in Draft, and only Shipped for a merged pull request (conductor#514)" do
    # The move back to Draft drops the Owner's approval (conductor#560).
    draft = @red |> Map.put(:column, "Draft") |> Map.delete(:approved)
    assert Lifecycle.ran(draft, results(draft)) == []

    merged = put_in(@red.pull_request.merged, true)
    assert Lifecycle.ran(merged, results(merged)) == [{Shipped, :pass}]
  end

  test "of_checks/3 gives one ChecksRan when the results or the commit change, and none when they stay" do
    now = {@red, results(@red)}

    assert [%ChecksRan{card: "c#1", head: "abc", checks: checks, hash: "v1:" <> _hex}] =
             Events.of_checks("c#1", {%{}, %{}}, now)

    assert List.last(checks) == %{"check" => "CIGreen", "result" => "fail"}
    assert Events.of_checks("c#1", now, now) == []

    pushed = %{@red | pull_request: %{@red.pull_request | head: "def", ci_commit: "def"}}
    assert [%ChecksRan{head: "def"}] = Events.of_checks("c#1", now, {pushed, results(pushed)})

    # No commit, no Event.
    none = %{column: "Build", approved: @approved}
    assert Events.of_checks("c#1", now, {none, results(none)}) == []
  end

  describe "the Checks of conductor#122" do
    @open %PullRequest{card: "c#1", number: 1, head: "abc", ci: "pending"}
    @merged %{@open | merged: true}

    test "NoBlockers fails only on an open blocker, and passes with no Blockers Fact" do
      blocker = %{card: "c#2", title: "The other Card", column: "Draft", since: nil}
      assert NoBlockers.check(%{blockers: [blocker]}) == :fail
      assert NoBlockers.check(%{blockers: []}) == :pass
      assert NoBlockers.check(%{}) == :pass
      assert NoBlockers.facts() == [:blockers]
      assert NoBlockers.fix() == nil
    end

    test "NotDraft fails on a WIP: title only" do
      assert NotDraft.check(%{pull_request: %{@open | title: "WIP: The report"}}) == :fail

      assert NotDraft.check(%{pull_request: %{@open | title: "The report, not WIP: yet"}}) ==
               :pass

      assert NotDraft.check(%{pull_request: %{@open | title: nil}}) == :pass
      assert NotDraft.check(%{pull_request: %{@merged | title: "WIP: The report"}}) == :pass
      assert NotDraft.check(%{}) == :pass
      assert NotDraft.fix() == nil
    end

    test "CommitMatches gives Wait while the CI result is of another commit than the newest" do
      assert CommitMatches.check(%{pull_request: %{@open | ci_commit: "old"}}) == :wait
      assert CommitMatches.check(%{pull_request: %{@open | ci_commit: "abc"}}) == :pass

      # A pull request with no reported commit does not pass it (Wait): the Check fails closed (conductor#408). With no
      # open pull request it passes, as PullRequestOpen stops the walk first.
      assert CommitMatches.check(%{pull_request: %{@open | ci_commit: nil}}) == :wait
      assert CommitMatches.check(%{pull_request: %{@open | ci_commit: nil, head: nil}}) == :wait
      assert CommitMatches.check(%{pull_request: %PullRequest{card: "c#1"}}) == :pass
      assert CommitMatches.check(%{pull_request: %{@merged | ci_commit: "old"}}) == :pass
      assert CommitMatches.fix() == nil
    end

    test "NoConflicts fails when the GitHost cannot merge, and its fix updates the branch" do
      assert NoConflicts.check(%{pull_request: %{@open | mergeable: false}}) == :fail
      assert NoConflicts.check(%{pull_request: %{@open | mergeable: true}}) == :pass
      assert NoConflicts.check(%{pull_request: %{@open | mergeable: nil}}) == :pass
      assert NoConflicts.check(%{pull_request: %{@merged | mergeable: false}}) == :pass
      assert NoConflicts.fix() == MasterCurrent.fix()
    end

    test "RequiredChecksReported gives Wait while a required check has no status on the newest commit" do
      required = ["PR QA / test (pull_request)", "Code Scan / code-scan (pull_request)"]
      checks = %RequiredChecks{card: "c#1", commit: "abc", required: required, reported: []}
      facts = %{pull_request: @open, required_checks: checks}

      assert RequiredChecksReported.check(facts) == :wait

      assert RequiredChecksReported.check(%{
               facts
               | required_checks: %{checks | reported: Enum.take(required, 1)}
             }) ==
               :wait

      reported = %{checks | reported: required ++ ["Secret Scan / secret-scan (pull_request)"]}
      assert RequiredChecksReported.check(%{facts | required_checks: reported}) == :pass

      # The statuses of an older commit do not count.
      assert RequiredChecksReported.check(%{facts | required_checks: %{reported | commit: "old"}}) ==
               :wait

      assert RequiredChecksReported.check(%{facts | required_checks: %{checks | required: []}}) ==
               :pass

      assert RequiredChecksReported.check(%{facts | pull_request: @merged}) == :pass

      # An open pull request with no read of its required checks does not pass it (Wait): the Check fails closed
      # (conductor#408).
      assert RequiredChecksReported.check(%{pull_request: @open}) == :wait

      assert RequiredChecksReported.check(%{facts | required_checks: %{reported | commit: nil}}) ==
               :wait

      assert RequiredChecksReported.check(%{pull_request: %PullRequest{card: "c#1"}}) == :pass
      assert RequiredChecksReported.fix() == nil
    end
  end

  # dendral/conductor#425: a Scenario that does not pass yet carries the :gap tag in the Epic test's runner, so CI
  # passes while the Epic is open. The tag never fails the Check; only an Epic test with no :gap tag closes the Epic.
  test "a :gap tag never fails EpicTestMatchesFeature, and only an Epic test with no :gap closes the Epic" do
    feature = "Feature: F\n  Scenario: S\n    Given a\n    When b\n    Then c\n"
    {scenarios, []} = Epic.feature("conductor#m3", feature)

    for runner <- ["", "  @tag :gap\n", "  @moduletag :gap\n", "  @tag(:gap)\n"] do
      gap? = runner != ""

      epic = %EpicFact{
        card: "c#1",
        epic: "conductor#m3",
        open?: true,
        scenarios: scenarios,
        test: Epic.test("abc", feature, runner)
      }

      open = %{epic: epic, pull_request: %PullRequest{card: "c#1", head: "abc", merged: false}}
      assert EpicTestMatchesFeature.check(open) == :pass

      merged = put_in(open.pull_request.merged, true)
      met = EpicMet.of("c#1", {%{}, nil}, {merged, :done})

      assert met ==
               if(gap?, do: [], else: [%EpicMet{card: "c#1", epic: "conductor#m3", head: "abc"}])
    end
  end
end
