defmodule Conductor.Core.Lifecycle.Checks.CommitMatches do
  @moduledoc """
  Passes when the GitHost reported the check results of the newest commit of the Card's pull request (conductor#122):
  the commit whose statuses gave the CI result (`ci_commit`) is `head`. So the CI Checks after it never read the result
  of an older commit. No Command fixes it: the GitHost Sensor reads the newest commit at its next pass. A merged pull
  request passes it, and so does a Fact with no `ci_commit` (a row saved before conductor#122): `CIEnded` then waits
  for a result.
  """

  @behaviour Conductor.Core.Lifecycle.CheckTemplate

  # The newest commit of the pull request, and the commit of its CI result.
  @impl true
  def facts, do: [:pull_request]

  @impl true
  def check(%{pull_request: %{merged: true}}), do: :pass

  def check(%{pull_request: %{ci_commit: commit, head: head}})
      when is_binary(commit) and commit != head,
      do: :fail

  def check(_facts), do: :pass

  @impl true
  def fix, do: nil

  # It only reads Facts.
  @impl true
  def outside_work?, do: false
end
