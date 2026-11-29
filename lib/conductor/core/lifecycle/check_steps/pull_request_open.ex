defmodule Conductor.Core.Lifecycle.CheckSteps.PullRequestOpen do
  @moduledoc "Passes when the Card has a pull request. The Engineer opens it, so no Command fixes it."

  @behaviour Conductor.Core.Lifecycle.CheckStep

  @impl true
  def check(%{pull_request: %{number: number}}) when is_integer(number), do: :pass
  def check(_facts), do: :fail

  @impl true
  def fix, do: nil
end
