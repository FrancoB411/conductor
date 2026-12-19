defmodule Conductor.Core.Lifecycle.Checks.MasterCurrent do
  @moduledoc """
  Passes when the branch of the Card's pull request has the newest commit of master (conductor#49): the GitHost names
  no master commit that the branch lacks (`behind`). Its fix Command updates the branch from master
  (`:update_branch`), so a merge of another Card never stops this one. The merge queue gives the fix (conductor#548):
  only the next green branch of each repo gets it, in its turn (`Conductor.Core.CommandPicker.admit/1`), and the stop
  of the walk here names no fingerprint, so the Card's own Event updates nothing. The queue keys the update by the
  newest commit of the pull request: an update gives a new commit, so the branch gets one update for each master
  commit it lacks in its turn. A request to run this Check again updates the branch at once.
  """

  @behaviour Conductor.Core.Lifecycle.CheckTemplate

  # The pull request, its newest commit and the master commit it lacks.
  @impl true
  def facts, do: [:pull_request]

  @impl true
  def check(%{pull_request: %{behind: behind}}) when is_binary(behind), do: :fail
  def check(_facts), do: :pass

  @impl true
  def fix, do: :update_branch

  # It only reads Facts.
  @impl true
  def outside_work?, do: false

  # The merge queue gives its fix (conductor#548).
  @impl true
  def queued?, do: true
end
