defmodule Conductor.Core.Events.MovedBackTest do
  @moduledoc """
  A Check that fails moves a Card back to an earlier Stage, and gives one `MovedBack` Event with its Reason
  (lib/conductor/core/events/moved_back.ex, conductor#59). A drop that is no failure gives none.
  """

  use ExUnit.Case, async: true

  alias Conductor.Core.CommandPicker
  alias Conductor.Core.Events.MovedBack
  alias Conductor.Core.Facts.CodeReview
  alias Conductor.Core.Facts.PullRequest
  alias Conductor.Core.Facts.Shortcuts
  alias Conductor.Core.Lifecycle.Checks.CIEnded
  alias Conductor.Core.Lifecycle.Checks.CodeReviewPassed
  alias Conductor.Core.Lifecycle.Checks.CommitMatches
  alias Conductor.Core.Lifecycle.Checks.MovedIntoBuild
  alias Conductor.Core.Lifecycle.Checks.NoShortcuts
  alias Conductor.Core.Lifecycle.Checks.RequiredChecksReported
  alias Conductor.Core.Lifecycle.Checks.ReviewNotFailed

  @card "conductor#1"
  @facts %{
    pull_request: %PullRequest{card: @card, head: "c0ffee1"},
    code_review: %CodeReview{
      card: @card,
      commit: "c0ffee1",
      round: 1,
      verdict: "fail",
      blocking: ["DOD 2"]
    }
  }
  @review %{stage: :review, fix: :review_code, fingerprint: "c0ffee1"}
  @failed %{stage: :build, fix: :fresh_start, fingerprint: "c0ffee1", check: ReviewNotFailed}

  test "a failed code review that drops the Stage from Review to Build gives one Event" do
    assert [event] = MovedBack.of(@card, @facts, @review, @failed)

    assert event == %MovedBack{
             card: @card,
             from: :review,
             to: :build,
             head: "c0ffee1",
             reason: "Moved back to Build: the code review failed on rows DOD 2."
           }
  end

  test "a Card with no pull request gives an Event with no commit" do
    assert [%MovedBack{head: nil}] =
             MovedBack.of(@card, Map.delete(@facts, :pull_request), @review, @failed)
  end

  test "the same Stage, a later Stage, a restart, the Owner's move and a new commit in Review give none" do
    assert MovedBack.of(@card, @facts, %{@review | stage: :build}, @failed) == []
    assert MovedBack.of(@card, @facts, %{@failed | stage: :draft}, @failed) == []
    assert MovedBack.of(@card, @facts, nil, @failed) == []

    assert MovedBack.of(@card, @facts, @review, %{@failed | stage: :draft, check: MovedIntoBuild}) ==
             []

    assert MovedBack.of(@card, @facts, @review, %{@failed | check: CIEnded}) == []

    # The waits on the reports of CI on a new commit (conductor#408): the GitHost Sensor sends the required checks
    # of the new commit just before its pull request, so one walk sees them of a newer commit than the head.
    assert MovedBack.of(@card, @facts, @review, %{@failed | check: RequiredChecksReported}) == []
    assert MovedBack.of(@card, @facts, @review, %{@failed | check: CommitMatches}) == []
    assert MovedBack.of(@card, @facts, @review, %{stage: :done, fix: nil, fingerprint: nil}) == []
  end

  # conductor#630: the review runs in Build, so a green new commit of a Card in Review waits in Build for its review.
  # That wait on Conductor's own work is no failure: no comment says that the Card moved back.
  test "a new green commit in Review that waits for its review or its search for shortcut tags gives none" do
    new = %{@facts | pull_request: %PullRequest{card: @card, head: "c0ffee2", ci: "success"}}
    waits = %{stage: :build, fix: :review_code, fingerprint: "c0ffee2", check: CodeReviewPassed}
    assert MovedBack.of(@card, new, @review, waits) == []

    shortcuts = %{waits | fix: :find_shortcuts, check: NoShortcuts}

    listed =
      Map.put(new, :shortcuts, %Shortcuts{card: @card, listed: ["sc-0f9566ea"], search: nil})

    assert MovedBack.of(@card, listed, @review, shortcuts) == []

    # One: a review whose budget is spent is a failure, so it gives its Event.
    spent = %{new | code_review: %{@facts.code_review | commit: "c0ffee2", verdict: "stop"}}

    assert [%MovedBack{reason: "Moved back to Build: CodeReviewPassed gave Fail."}] =
             MovedBack.of(@card, spent, @review, %{waits | fix: nil, fingerprint: nil})
  end

  test "the CommandPicker picks one comment of the Reason, once for each Stage and commit" do
    [event] = MovedBack.of(@card, @facts, @review, @failed)

    assert CommandPicker.back(event) == [
             %{
               command: :report_change,
               card: @card,
               fingerprint: "conductor#1:moved-back:build:c0ffee1",
               text: "Moved back to Build: the code review failed on rows DOD 2."
             }
           ]

    assert [%{fingerprint: "conductor#1:moved-back:draft:none"}] =
             CommandPicker.back(%{event | to: :draft, head: nil})
  end
end
