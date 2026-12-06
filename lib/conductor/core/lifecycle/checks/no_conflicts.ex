defmodule Conductor.Core.Lifecycle.Checks.NoConflicts do
  @moduledoc """
  Passes when the GitHost reports no merge conflict between the Card's pull request and master (conductor#122): its
  `mergeable` is not false. Its fix Command is the one of MasterCurrent (`:update_branch`, conductor#49): the GitHost
  refuses to update a branch that master conflicts with, and the conflict goes to the Engineer as one line for each
  commit, so the Engineer merges master and pushes. A merged pull request passes it, and so does a Fact with no
  `mergeable` (a row saved before conductor#122).

  Gitea reports `mergeable` false for a moment after a push, while it checks the new commit. The walk then stops here
  for that moment: the update finds no conflict, so it only brings in a newer master, as the fix of MasterCurrent
  would, and the next read passes the Check.
  """

  @behaviour Conductor.Core.Lifecycle.CheckTemplate

  # The pull request and whether the GitHost can merge it.
  @impl true
  def facts, do: [:pull_request]

  @impl true
  def check(%{pull_request: %{merged: true}}), do: :pass
  def check(%{pull_request: %{mergeable: false}}), do: :fail
  def check(_facts), do: :pass

  @impl true
  def fix, do: :update_branch

  # It only reads Facts.
  @impl true
  def outside_work?, do: false
end
