defmodule Conductor.Core.MasterCurrentTest do
  @moduledoc """
  The Check MasterCurrent fails on a branch behind master, and its fix, the update of the branch, is keyed by the newest
  commit of the pull request (lib/conductor/core/lifecycle/checks/master_current.ex, conductor#49).
  """

  use ExUnit.Case, async: true

  alias Conductor.Core.CommandPicker
  alias Conductor.Core.Events.CardChanged
  alias Conductor.Core.Facts.Card
  alias Conductor.Core.Facts.PullRequest
  alias Conductor.Core.Lifecycle.Checks.MasterCurrent
  alias Conductor.Core.Lifecycle.ValidSpec

  # The Owner's approval: the Owner moved the Card out of Draft, so MovedIntoBuild passes (conductor#560).
  @approved %Card{card: "c#1"}

  # A Card in Build whose pull request at abc passed CI, and lacks the master commit m2.
  @behind %{
    column: "Build",
    approved: @approved,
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
    refute MasterCurrent.outside_work?()
  end

  test "the walk stops a green branch behind master at MasterCurrent, and the merge queue gives its update" do
    # The stop names no fingerprint, so the Card's own Event updates no branch: the merge queue of the Build queue pass
    # updates it in its turn, keyed by the newest commit (conductor#548).
    assert {%{stage: :build, check: MasterCurrent, fix: :update_branch, fingerprint: nil},
            _results} =
             ValidSpec.walk("c#1", @behind, %{})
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
