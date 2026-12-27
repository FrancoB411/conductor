defmodule Conductor.Core.MasterCurrentTest do
  @moduledoc """
  The Check MasterCurrent fails on a branch behind master, and its fix, the update of the branch, is keyed by the newest
  commit of the pull request (lib/conductor/core/lifecycle/checks/master_current.ex, conductor#49).
  """

  use ExUnit.Case, async: true

  alias Conductor.Core.CommandPicker
  alias Conductor.Core.Events.CardChanged
  alias Conductor.Core.Facts.Card
  alias Conductor.Core.Facts.CodeReview
  alias Conductor.Core.Facts.PullRequest
  alias Conductor.Core.Lifecycle.Checks.CodeReviewPassed
  alias Conductor.Core.Lifecycle.Checks.MasterCurrent
  alias Conductor.Core.Lifecycle.ValidSpec

  # The Owner's approval: the Owner moved the Card out of Draft, so MovedIntoBuild passes (conductor#560).
  @approved %Card{card: "c#1"}

  # A Card in Build whose pull request at abc passed CI and the code review, and lacks the master commit m2. The review
  # comes before MasterCurrent (conductor#630).
  @behind %{
    column: "Build",
    approved: @approved,
    card: %Card{card: "c#1", labels: []},
    code_review: %CodeReview{card: "c#1", commit: "abc", round: 1, verdict: "pass", blocking: []},
    pull_request: %PullRequest{
      card: "c#1",
      number: 1,
      head: "abc",
      ci: "success",
      ci_commit: "abc",
      behind: "m2"
    }
  }

  test "fails on a branch behind master, and passes on a branch with the newest master" do
    assert MasterCurrent.check(@behind) == :fail
    assert MasterCurrent.check(put_in(@behind.pull_request.behind, nil)) == :pass
    assert MasterCurrent.fix() == :update_branch

    # It waits on the update of the branch, so the walk runs it after the code review (conductor#630).
    assert MasterCurrent.outside_work?()
  end

  test "passes a green branch behind master that needs no second CI run, and no other one (conductor#777)" do
    read = %{changed: ["lib/a.ex"], gained: ["lib/b.ex"], master_ci: "success"}
    pull_request = PullRequest.with_second_ci(@behind.pull_request, read)
    assert MasterCurrent.check(%{@behind | pull_request: pull_request}) == :pass

    pending = PullRequest.with_second_ci(%{@behind.pull_request | ci: "pending"}, read)
    assert MasterCurrent.check(%{@behind | pull_request: pending}) == :fail

    unread = PullRequest.with_second_ci(@behind.pull_request, nil)
    assert MasterCurrent.check(%{@behind | pull_request: unread}) == :fail
  end

  test "the walk stops a green branch behind master at MasterCurrent, and the merge queue gives its update" do
    # The stop names no fingerprint, so the Card's own Event updates no branch: the merge queue of the Build queue pass
    # updates it in its turn, keyed by the newest commit (conductor#548).
    assert {%{stage: :build, check: MasterCurrent, fix: :update_branch, fingerprint: nil},
            _results} =
             ValidSpec.walk("c#1", @behind, %{})
  end

  test "a green branch behind master with no review of its newest commit gets the review first, and no update" do
    unreviewed = Map.delete(@behind, :code_review)

    assert {%{stage: :build, check: CodeReviewPassed, fix: :review_code}, _results} =
             ValidSpec.walk("c#1", unreviewed, %{})
  end

  test "a red CI goes to the Engineer first: the walk stops at CIGreen, before MasterCurrent" do
    red = put_in(@behind.pull_request.ci, "failure")
    assert {%{fix: :tell_engineer}, _results} = ValidSpec.walk("c#1", red, %{})
  end

  test "the CommandPicker picks the update of the branch at the newest commit and master, and pick/1 does not" do
    event = %CardChanged{
      card: "c#1",
      stage: :build,
      fix: :update_branch,
      fingerprint: "v1:master-current",
      head: "abc",
      behind: "m2",
      column: "Build"
    }

    assert CommandPicker.update(event) == [
             %{
               command: :update_branch,
               card: "c#1",
               fingerprint: "v1:master-current",
               head: "abc",
               master: "m2",
               fix: true
             }
           ]

    refute Enum.any?(CommandPicker.pick(event), &(&1.command == :update_branch))
    assert CommandPicker.update(%{event | fix: :tell_engineer}) == []
  end

  # conductor#495: the GitHost names no master commit for a branch that holds master, even when Gitea's stored merge
  # base is old; the walk then picks no update. A branch that lacks master still gets its update (the test above).
  test "a branch with the newest master passes MasterCurrent, and the walk picks no update of the branch" do
    current = put_in(@behind.pull_request.behind, nil)
    assert {stop, _results} = ValidSpec.walk("c#1", current, %{})
    refute match?(%{fix: :update_branch}, stop)
  end
end
