defmodule Conductor.Core.Lifecycle.CheckSteps.CIEnded do
  @moduledoc """
  Passes when CI ended on the newest commit of the Card's pull request: green (`success`) or red (`failure`, `error`,
  the red states of `Conductor.Core.Facts.FailedCommits`). Any other state, such as no result yet, `pending` or a state
  that Gitea may add, means CI runs, and no Command fixes it: Conductor waits (conductor#66).
  """

  @behaviour Conductor.Core.Lifecycle.CheckStep

  @ended ~w(success failure error)

  @impl true
  def check(%{pull_request: %{ci: ci}}) when ci in @ended, do: :pass
  def check(_facts), do: :fail

  @impl true
  def fix, do: nil
end
