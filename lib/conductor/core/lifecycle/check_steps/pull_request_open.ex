defmodule Conductor.Core.Lifecycle.CheckSteps.PullRequestOpen do
  @moduledoc """
  Passes when the Card has a pull request. The Engineer opens it, so the fix Command starts the Card's Engineer
  (`:start_engineer`), which starts nothing when the Engineer runs already.
  """

  @behaviour Conductor.Core.Lifecycle.CheckStep

  # The pull request and its number.
  @impl true
  def facts, do: [:pull_request]

  @impl true
  def check(%{pull_request: %{number: number}}) when is_integer(number), do: :pass
  def check(_facts), do: :fail

  @impl true
  def fix, do: :start_engineer
end
