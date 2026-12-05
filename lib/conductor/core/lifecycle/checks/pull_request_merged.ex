defmodule Conductor.Core.Lifecycle.Checks.PullRequestMerged do
  @moduledoc """
  Passes when the Card's pull request is merged. Its fix Command is the merge: once every earlier Check passes,
  the CommandPicker picks `:merge_pull_request`.
  """

  @behaviour Conductor.Core.Lifecycle.CheckTemplate

  # The pull request, its newest commit and its merge.
  @impl true
  def facts, do: [:pull_request]

  @impl true
  def check(%{pull_request: %{merged: true}}), do: :pass
  def check(_facts), do: :fail

  @impl true
  def fix, do: :merge_pull_request

  # It waits on the merge, which its fix Command does.
  @impl true
  def outside_work?, do: true
end
