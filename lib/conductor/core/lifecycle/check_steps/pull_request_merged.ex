defmodule Conductor.Core.Lifecycle.CheckSteps.PullRequestMerged do
  @moduledoc """
  Passes when the Card's pull request is merged. Its fix Command is the merge: once every earlier CheckStep passes,
  the CommandPicker picks `:merge_pull_request`.
  """

  @behaviour Conductor.Core.Lifecycle.CheckStep

  # The pull request, its newest commit and its merge.
  @impl true
  def facts, do: [:pull_request]

  @impl true
  def check(%{pull_request: %{merged: true}}), do: :pass
  def check(_facts), do: :fail

  @impl true
  def fix, do: :merge_pull_request
end
