defmodule Conductor.Core.Lifecycle.Checks.MasterCurrent do
  @moduledoc """
  Passes when the branch of the Card's pull request has the newest commit of master (conductor#49): the GitHost names
  no master commit that the branch lacks (`behind`). Its fix Command updates the branch from master
  (`:update_branch`), so a merge of another Card never stops this one. The walk keys the fix by the newest commit of
  the pull request: an update gives a new commit, so the branch gets one update for each master commit it lacks, and a
  conflict goes to the Engineer once for each commit.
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
end
