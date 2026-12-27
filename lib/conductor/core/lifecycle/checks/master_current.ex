defmodule Conductor.Core.Lifecycle.Checks.MasterCurrent do
  @moduledoc """
  Passes when the branch of the Card's pull request has the newest commit of master (conductor#49): the GitHost names
  no master commit that the branch lacks (`behind`). It also passes a branch behind master that needs no second CI run
  (`second_ci` false, conductor#777): master changed no code file that the branch changes, and the CI of master is not
  red (`Conductor.Core.SecondCI`). So that Card merges at once, and never waits in the merge queue.

  Its fix Command updates the branch from master
  (`:update_branch`), so a merge of another Card never stops this one. The merge queue gives the fix (conductor#548):
  only the next green branch of each repo gets it, in its turn (`Conductor.Core.CommandPicker.admit/1`), and the stop
  of the walk here names no fingerprint, so the Card's own Event updates nothing. The queue keys the update by the
  newest commit of the pull request and the master commit it lacks (conductor#574): an update that changed nothing
  never drops the update for a newer master. A request to run this Check again updates the branch at once.

  It waits on outside work, the update of the branch on the GitHost in the merge queue's turn, so the walk runs it after
  the code review (conductor#630; docs/decisions/20261220223331-review-before-the-branch-update.md): a review takes
  about one minute, and an update costs a merge-queue turn and a second CI run.
  """

  @behaviour Conductor.Core.Lifecycle.CheckTemplate

  # The pull request, its newest commit and the master commit it lacks.
  @impl true
  def facts, do: [:pull_request]

  @impl true
  def check(%{pull_request: %{second_ci: false}}), do: :pass
  def check(%{pull_request: %{behind: behind}}) when is_binary(behind), do: :fail
  def check(_facts), do: :pass

  @impl true
  def fix, do: :update_branch

  # It waits on the update of the branch, which its fix Command runs in the merge queue's turn.
  @impl true
  def outside_work?, do: true
end
