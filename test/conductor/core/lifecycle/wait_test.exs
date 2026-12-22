defmodule Conductor.Core.Lifecycle.WaitTest do
  @moduledoc """
  dendral/conductor#470: a Check that does not pass only because outside work still runs gives Wait, never Fail. The
  walk stops at Wait as it stops at Fail, so the Card does not move (guides/architecture/card-lifecycle.md, "Each Check
  stops a Card until it passes"), and Conductor posts Wait as `pending`, never as `failure`.

  The second test keeps the class of the bug: a waiting state posted with the color of a failure. It runs every Check
  on Facts where its outside work still runs, and it fails when a new Check is in neither list, so the author of each
  new Check decides whether it waits.
  """

  use ExUnit.Case, async: true

  alias Conductor.Core.Facts.Card
  alias Conductor.Core.Facts.CodeReview
  alias Conductor.Core.Facts.PullRequest
  alias Conductor.Core.Facts.RequiredChecks
  alias Conductor.Core.Facts.Shortcuts
  alias Conductor.Core.Facts.Unanswered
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
  alias Conductor.Core.Lifecycle.Checks.SpecValid
  alias Conductor.Core.Lifecycle.ValidSpec

  # The Owner's approval: the Owner moved the Card out of Draft, so MovedIntoBuild passes (conductor#560).
  @approved %Card{card: "c#1"}

  @open %PullRequest{card: "c#1", number: 1, head: "abc", ci: "pending", ci_commit: "abc"}

  # A Card in Build whose CI waits in the queue on the newest commit; every other Check before CIEnded passes.
  @queued %{column: "Build", approved: @approved, pull_request: @open}

  test "a Wait stops the walk as a Fail does, and a Pass in its place lets the walk go on" do
    {walk, results} = ValidSpec.walk("c#1", @queued, %{})
    assert %{result: :wait} = results[CIEnded]
    assert %{stage: :build, check: CIEnded, fix: nil} = walk
    assert List.last(Lifecycle.ran(@queued, results)) == {CIEnded, :wait}

    # The same saved result as Fail gives the same walk; as Pass, the walk goes past CIEnded.
    as_fail = put_in(results, [CIEnded, :result], :fail)
    assert ValidSpec.walk("c#1", @queued, as_fail) |> elem(0) == walk

    as_pass = put_in(results, [CIEnded, :result], :pass)
    refute (ValidSpec.walk("c#1", @queued, as_pass) |> elem(0)).check == CIEnded
  end

  # Each Check that waits on outside work, with Facts where that work still runs: CI in the queue or not started, a
  # read of the GitHost that the Sensor has not made yet, a code review or a search that runs, and a merge that has
  # not come.
  @running %{
    CIEnded => [%{pull_request: @open}, %{pull_request: %{@open | ci: nil}}],
    RequiredChecksReported => [
      %{
        pull_request: @open,
        required_checks: %RequiredChecks{
          card: "c#1",
          commit: "abc",
          required: ["PR QA / test (pull_request)"],
          reported: []
        }
      },
      %{pull_request: @open}
    ],
    CommitMatches => [%{pull_request: %{@open | ci_commit: "old"}}],
    CodeReviewPassed => [
      %{pull_request: @open},
      %{
        pull_request: @open,
        code_review: %CodeReview{card: "c#1", commit: "old", round: 1, verdict: "pass"}
      }
    ],
    NoShortcuts => [
      %{pull_request: @open, shortcuts: %Shortcuts{card: "c#1", listed: ["SHORTCUT-1"]}}
    ],
    # The Engineer has not ended the turn that reads a Comment (conductor#696).
    CommentAnswered => [%{unanswered: %Unanswered{card: "c#1", told: ["comment:1"]}}],
    Reversible => [
      %{pull_request: @open},
      %{
        pull_request: @open,
        card: %Card{card: "c#1", labels: ["change/" <> "irreversible"]}
      }
    ],
    PullRequestMerged => [%{pull_request: @open}],
    # The smoke tests on the merge commit have not reported, or still run (conductor#514).
    Shipped => [
      %{smoke: true, pull_request: %{@open | merged: true, merge_commit: "m1"}},
      %{
        smoke: true,
        pull_request: %{@open | merged: true, merge_commit: "m1", merge_ci: "pending"}
      }
    ]
  }

  # The Checks that read only Facts that Conductor or a person set, so none of them waits on outside work.
  @never_waits [
    MovedIntoBuild,
    NoBlockers,
    SpecValid,
    PullRequestOpen,
    NotDraft,
    NoConflicts,
    ReviewNotFailed,
    EpicTestMatchesFeature,
    CIGreen,
    MasterCurrent
  ]

  test "no Check gives Fail while its outside work still runs, and each Check is in one list" do
    assert MapSet.new(Map.keys(@running) ++ @never_waits) == MapSet.new(Lifecycle.checks())

    for {check, cases} <- @running, facts <- cases do
      assert check.check(facts) == :wait, "#{inspect(check)} on #{inspect(facts)}"
    end
  end
end
