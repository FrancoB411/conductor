defmodule Conductor.Core.LifecycleTest do
  @moduledoc "The walk of the three Transitions gives one Stage for one set of Facts (lib/conductor/core/lifecycle.ex)."

  use ExUnit.Case, async: true

  alias Conductor.Core.Facts.Card
  alias Conductor.Core.Facts.CodeReview
  alias Conductor.Core.Facts.PullRequest

  alias Conductor.Core.Fingerprinter
  alias Conductor.Core.Lifecycle.Checks.CIEnded
  alias Conductor.Core.Lifecycle.Checks.CIGreen
  alias Conductor.Core.Lifecycle.Checks.CodeReviewPassed
  alias Conductor.Core.Lifecycle.Checks.MasterCurrent
  alias Conductor.Core.Lifecycle.Checks.MovedIntoBuild
  alias Conductor.Core.Lifecycle.Checks.PullRequestMerged
  alias Conductor.Core.Lifecycle.Checks.PullRequestOpen
  alias Conductor.Core.Lifecycle.Checks.Reversible
  alias Conductor.Core.Lifecycle.Checks.ReviewNotFailed
  alias Conductor.Core.Lifecycle.ValidSpec

  # The Owner's approval: the Owner moved the Card out of Draft, so MovedIntoBuild passes (conductor#560).
  @approved %Card{card: "c#1"}

  @open %PullRequest{card: "c#1", number: 1, head: "abc", ci: "pending", ci_commit: "abc"}
  # A reversible Card: no Irreversible label, so the Owner's move into Build approved its merge (conductor#84).
  @reversible %Card{card: "c#1", labels: ["Building"]}
  # Conductor's code review passed the newest commit, abc (conductor#165).
  @passed %CodeReview{card: "c#1", commit: "abc", round: 1, verdict: "pass"}

  # The walk of `facts` with no saved result.
  defp walk(facts), do: "c#1" |> ValidSpec.walk(facts, %{}) |> elem(0)

  # The fingerprint of `check` with `facts`: the fingerprint of the fix of a Check that stops the walk (conductor#574).
  defp fp(check, facts), do: Fingerprinter.fingerprint(check, facts)

  # The walk names the Check that stops it, so the Reason of a move back names it (conductor#59).
  test "each set of Facts gives its Stage and the fix of the Check that stops it" do
    assert walk(%{}) == %{stage: :draft, fix: nil, fingerprint: nil, check: MovedIntoBuild}
    assert walk(%{column: "Draft"}).stage == :draft

    # With no pull request, the walk stops at PullRequestOpen, which has no fix: the CommandPicker starts the Engineer
    # of every Card in Build (conductor#103).
    assert walk(%{column: "Build", approved: @approved}) ==
             %{stage: :build, fix: nil, fingerprint: nil, check: PullRequestOpen}

    assert walk(%{column: "Build", approved: @approved, pull_request: %PullRequest{card: "c#1"}}).stage ==
             :build

    # An open pull request whose CI runs keeps the Card in Build, with no fix: the walk stops at CIEnded (conductor#66).
    assert walk(%{column: "Build", approved: @approved, pull_request: @open}) == %{
             stage: :build,
             fix: nil,
             fingerprint: nil,
             check: CIEnded
           }

    # A red CI stops the walk at CIGreen, whose fix tells the Engineer about the newest commit (conductor#66). The
    # fingerprint of a fix is that of its Check, which says that the fix runs; ObanUniqueJob keys the tell by the commit
    # it names, so the Engineer hears once for each red commit (conductor#574).
    for red <- ["failure", "error"] do
      facts = %{column: "Build", approved: @approved, pull_request: %{@open | ci: red}}

      assert walk(facts) ==
               %{
                 stage: :build,
                 fix: :tell_engineer,
                 fingerprint: fp(CIGreen, facts),
                 check: CIGreen
               }
    end

    green = %{@open | ci: "success"}

    # With no code review of the newest commit, the walk stops at CodeReviewPassed in Build, whose fix reviews that
    # commit right after the first green CI (conductor#630).
    unreviewed = %{column: "Build", approved: @approved, card: @reversible, pull_request: green}

    assert walk(unreviewed) == %{
             stage: :build,
             fix: :review_code,
             fingerprint: fp(CodeReviewPassed, unreviewed),
             check: CodeReviewPassed
           }

    facts = %{
      column: "Build",
      approved: @approved,
      card: @reversible,
      pull_request: green,
      code_review: @passed
    }

    assert walk(facts) == %{
             stage: :review,
             fix: :merge_pull_request,
             fingerprint: Fingerprinter.fingerprint(PullRequestMerged, facts),
             check: PullRequestMerged
           }

    assert walk(%{column: "Build", approved: @approved, pull_request: %{green | merged: true}}).stage ==
             :done
  end

  # conductor#84: the Check Reversible stops an Irreversible Card before the merge, with no fix: Conductor waits
  # on the Owner's merge, and the Owner's merge passes it.
  test "an Irreversible Card with green CI waits in Review on the Owner's merge" do
    green = %{@open | ci: "success"}
    irreversible = %{@reversible | labels: ["Building", "change/irreversible"]}

    assert walk(%{
             column: "Review",
             approved: @approved,
             card: irreversible,
             pull_request: green,
             code_review: @passed
           }) ==
             %{stage: :review, fix: nil, fingerprint: nil, check: Reversible}

    assert walk(%{
             column: "Review",
             approved: @approved,
             card: irreversible,
             pull_request: %{green | merged: true}
           }).stage ==
             :done

    # Conductor reads the label by its full scoped name only (conductor#216): the old unscoped names do not hold the
    # Card.
    unscoped = %{@reversible | labels: ["Irreversible", "irreversible"]}

    assert %{fix: :merge_pull_request} =
             walk(%{
               column: "Review",
               approved: @approved,
               card: unscoped,
               pull_request: green,
               code_review: @passed
             })

    # Conductor never merges a Card whose label it has not read.
    assert walk(%{
             column: "Review",
             approved: @approved,
             pull_request: green,
             code_review: @passed
           }) ==
             %{stage: :review, fix: nil, fingerprint: nil, check: Reversible}
  end

  # conductor#165: the code review of the newest commit decides the walk after CI.
  test "a failed code review sends the Card back to Build, and a spent budget holds it in Build with no fix" do
    green = %{@open | ci: "success"}
    facts = %{column: "Review", approved: @approved, card: @reversible, pull_request: green}

    # A failed review with fix tries left: the Card is in Build, and its fix is the Fresh Start that names the commit.
    failed = %{@passed | verdict: "fail", blocking: ["DOD 2"]}

    failed_facts = Map.put(facts, :code_review, failed)

    assert walk(failed_facts) == %{
             stage: :build,
             fix: :fresh_start,
             fingerprint: fp(ReviewNotFailed, failed_facts),
             check: ReviewNotFailed
           }

    # The review after the last fix try still blocks: the Card waits in Build for the Owner (conductor#630), and no
    # Command reviews it again.
    stopped = %{failed | round: 3, verdict: "stop"}

    assert walk(Map.put(facts, :code_review, stopped)) ==
             %{stage: :build, fix: :review_code, fingerprint: nil, check: CodeReviewPassed}

    # A review of an older commit counts for nothing: the Engineer pushed, so the new commit gets its own review.
    pushed = %{facts | pull_request: %{green | head: "def", ci_commit: "def"}}

    for review <- [failed, stopped, @passed] do
      facts = Map.put(pushed, :code_review, review)

      assert walk(facts) == %{
               stage: :build,
               fix: :review_code,
               fingerprint: fp(CodeReviewPassed, facts),
               check: CodeReviewPassed
             }
    end

    # A pull request that the Owner merged reaches Done, whatever its review said.
    merged = %{facts | pull_request: %{green | merged: true}}

    for review <- [nil, failed, stopped] do
      assert walk(Map.put(merged, :code_review, review)).stage == :done
    end
  end

  # conductor#630 with conductor#590: the review runs before the branch update, and a passed review carries over it.
  test "a passed review carries over the branch update, so the update commit merges with no second review" do
    reviewed = %{
      column: "Build",
      approved: @approved,
      card: @reversible,
      pull_request: %{@open | ci: "success", behind: "m2"},
      code_review: @passed
    }

    # The review of abc passed, so the walk reaches MasterCurrent, whose fix the merge queue runs.
    assert %{stage: :build, check: MasterCurrent, fix: :update_branch} = walk(reviewed)

    # The update gives the commit upd, and CI passes on it. The review of abc does not count for upd: the walk stops at
    # CodeReviewPassed, whose fix, ReviewCode, writes the pass of abc again for upd with no call to the Reviewer.
    updated = %{reviewed | pull_request: %{@open | head: "upd", ci_commit: "upd", ci: "success"}}

    assert walk(updated) == %{
             stage: :build,
             fix: :review_code,
             fingerprint: fp(CodeReviewPassed, updated),
             check: CodeReviewPassed
           }

    # With the carried pass of upd, the walk goes to the merge.
    carried = %{updated | code_review: %{@passed | commit: "upd"}}
    assert %{stage: :review, check: PullRequestMerged, fix: :merge_pull_request} = walk(carried)
  end

  # conductor#630: a restart keeps no code review (CardState), and the GitHost Sensor reads it again before the pull
  # request. Until that read, a walk that reaches CodeReviewPassed holds the Card at the Stage of its column, with no
  # fix: no move back to Build, no review and no merge before the read (the rule of conductor#40: a restart moves no
  # Card).
  test "an unread code review holds the Card at the Stage of its column, with no fix" do
    green = %{@open | ci: "success"}

    restarted = %{
      approved: @approved,
      card: @reversible,
      pull_request: green,
      review_unread: true
    }

    # One: a Card in Review stays in Review, and the walk picks no merge before the read.
    assert walk(Map.put(restarted, :column, "Review")) ==
             %{stage: :review, fix: nil, fingerprint: nil, check: CodeReviewPassed}

    # One: a Card in Build stays in Build, and the walk picks no second review before the read.
    assert walk(Map.put(restarted, :column, "Build")) ==
             %{stage: :build, fix: nil, fingerprint: nil, check: CodeReviewPassed}

    # Many: the GitHost Sensor reads the review before the pull request. A passed review of the saved head still holds
    # the Card with no fix, so the walk picks no merge of a commit that the pull request may no longer name.
    reviewed = restarted |> Map.put(:column, "Review") |> Map.put(:code_review, @passed)

    assert walk(reviewed) ==
             %{stage: :review, fix: nil, fingerprint: nil, check: CodeReviewPassed}

    # Zero: with no mark, the same Card in Review goes back to Build for its review, as before.
    assert %{stage: :build, fix: :review_code} =
             walk(restarted |> Map.delete(:review_unread) |> Map.put(:column, "Review"))

    # Boundaries: a Check before CodeReviewPassed still stops the walk as before, and a merged pull request is Done.
    running = %{restarted | pull_request: @open} |> Map.put(:column, "Review")
    assert %{stage: :build, check: CIEnded} = walk(running)

    merged = %{restarted | pull_request: %{green | merged: true}} |> Map.put(:column, "Review")
    assert walk(merged).stage == :done
  end

  # conductor#193: ReviewToDone holds no copy of a BuildToReview Check, so a new head in Review stops the walk at
  # BuildToReview (test/features/conductor-193.feature, scenario 2).
  test "a new head in Review gives Build while its CI runs or after it fails" do
    reviewed = %{column: "Review", approved: @approved, card: @reversible, code_review: @passed}

    assert walk(Map.put(reviewed, :pull_request, %{@open | head: "def", ci_commit: "def"})) ==
             %{stage: :build, fix: nil, fingerprint: nil, check: CIEnded}

    red =
      Map.put(reviewed, :pull_request, %{@open | head: "def", ci: "failure", ci_commit: "def"})

    assert walk(red) ==
             %{stage: :build, fix: :tell_engineer, fingerprint: fp(CIGreen, red), check: CIGreen}
  end

  # conductor#171: a person's merge ends the Card as Conductor's merge does, whatever Check would stop the walk
  # before PullRequestMerged. The Owner's move into Build still comes first: Draft is the Owner's.
  test "a merged pull request gives Done with no fix, in every column after Draft and with every CI result" do
    irreversible = %{@reversible | labels: ["change/irreversible"]}

    for column <- ["Build", "Review", "Done"],
        ci <- [nil, "pending", "failure", "error", "success"],
        card <- [nil, @reversible, irreversible] do
      facts =
        for {kind, fact} <- [
              column: column,
              approved: @approved,
              card: card,
              pull_request: %{@open | ci: ci, merged: true}
            ],
            fact != nil,
            into: %{},
            do: {kind, fact}

      assert walk(facts) == %{stage: :done, fix: nil, fingerprint: nil},
             inspect({column, ci, card})
    end

    # Boundaries: a merged Card in Draft, or in no column the Board Sensor read yet, waits on the Owner's move.
    for column <- [nil, "Draft"] do
      merged = %{@open | ci: "failure", merged: true}
      assert walk(%{column: column, pull_request: merged}).stage == :draft, inspect(column)
    end

    # Zero: a pull request that is not merged walks the Checks as before.
    assert walk(%{column: "Build", approved: @approved, pull_request: %{@open | ci: nil}}).stage ==
             :build
  end

  test "the same Facts always give the same Stage" do
    facts = %{column: "Build", approved: @approved, pull_request: %{@open | ci: "success"}}
    assert ValidSpec.walk("c#1", facts, %{}) == ValidSpec.walk("c#1", facts, %{})
  end

  describe "the saved results (conductor#71)" do
    # CI ended red: the walk passes CIEnded and stops at CIGreen.
    @red %PullRequest{card: "c#1", number: 1, head: "abc", ci: "failure", ci_commit: "abc"}

    test "Zero: with no saved result, the walk runs each Check it reaches and saves its result" do
      facts = %{column: "Build", approved: @approved, pull_request: @red}
      {_walk, results} = ValidSpec.walk("c#1", facts, %{})

      assert results[CIGreen] == %{
               fingerprint: Fingerprinter.fingerprint(CIGreen, facts),
               result: :fail
             }

      # The walk stops at CIGreen, so it never reaches PullRequestMerged.
      refute Map.has_key?(results, PullRequestMerged)
    end

    test "One: the walk reuses a saved result while its fingerprint stays the same" do
      facts = %{column: "Build", approved: @approved, pull_request: @red}

      saved = %{
        CIGreen => %{fingerprint: Fingerprinter.fingerprint(CIGreen, facts), result: :pass}
      }

      # CI ended red, so a new run of CIGreen fails; the saved Pass moves the walk on to the code review
      # (conductor#630).
      assert {%{stage: :build, check: CodeReviewPassed}, ^saved} =
               ValidSpec.walk("c#1", facts, saved) |> keep(CIGreen)
    end

    test "Many: a change of a Fact the Check reads runs it again; a change of another Fact does not" do
      facts = %{column: "Build", approved: @approved, pull_request: @red}
      {_walk, saved} = ValidSpec.walk("c#1", facts, %{})

      {walk, results} = ValidSpec.walk("c#1", %{facts | column: "Review"}, saved)
      assert walk.stage == :build
      assert results[CIGreen] == saved[CIGreen]

      green = %{facts | pull_request: %{@open | ci: "success"}}
      {_walk, results} = ValidSpec.walk("c#1", green, saved)
      assert %{result: :pass} = results[CIGreen]
      refute results[CIGreen].fingerprint == saved[CIGreen].fingerprint
    end

    test "Boundaries: the merge fingerprint changes with any Fact of the pull request, also when its newest commit does not" do
      green = %{
        column: "Review",
        approved: @approved,
        card: @reversible,
        pull_request: %{@open | ci: "success"},
        code_review: @passed
      }

      {merge, _results} = ValidSpec.walk("c#1", green, %{})
      reopened = %{green | pull_request: %{green.pull_request | number: 2}}
      {merge_again, _results} = ValidSpec.walk("c#1", reopened, %{})

      assert merge.fix == :merge_pull_request
      assert merge_again.fix == :merge_pull_request
      refute merge.fingerprint == merge_again.fingerprint
      # PullRequestMerged does not read the Board column, so a move keeps the merge fingerprint.
      {moved, _results} = ValidSpec.walk("c#1", %{green | column: "Build"}, %{})
      assert moved.fingerprint == merge.fingerprint
    end
  end

  # The walk and its results, with only the saved result of `step`.
  defp keep({walk, results}, step), do: {walk, Map.take(results, [step])}
end
