defmodule Conductor.Core.Lifecycle.Checks.CommitMatches do
  @moduledoc """
  Passes when the GitHost reported the check results of the newest commit of the Card's pull request (conductor#122):
  the commit whose statuses gave the CI result (`ci_commit`) is `head`. So the CI Checks after it never read the result
  of an older commit. No Command fixes it: it gives Wait, never Fail, and the GitHost Sensor reads the newest commit at
  its next pass (conductor#470). A merged pull request passes it.

  It fails closed (conductor#408): an open pull request with no `ci_commit`, or with no `head`, does not pass it
  (Wait), so a row saved before conductor#122 never lets the CI result of an older commit count for the newest. The Gitea Adapter always gives
  `ci_commit`, so the next read of the Sensor ends that wait. With no open pull request it passes: `PullRequestOpen`
  stops the walk then.
  """

  @behaviour Conductor.Core.Lifecycle.CheckTemplate

  # The newest commit of the pull request, and the commit of its CI result.
  @impl true
  def facts, do: [:pull_request]

  @impl true
  def check(%{pull_request: %{merged: true}}), do: :pass

  def check(%{pull_request: %{ci_commit: head, head: head}}) when is_binary(head), do: :pass

  def check(%{pull_request: %{number: number}}) when is_integer(number), do: :wait

  def check(_facts), do: :pass

  @impl true
  def fix, do: nil

  # It only reads Facts.
  @impl true
  def outside_work?, do: false
end
