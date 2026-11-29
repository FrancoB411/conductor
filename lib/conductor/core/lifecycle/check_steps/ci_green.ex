defmodule Conductor.Core.Lifecycle.CheckSteps.CIGreen do
  @moduledoc "Passes when CI passed on the Card's pull request. The Engineer fixes a red CI, so no Command fixes it."

  @behaviour Conductor.Core.Lifecycle.CheckStep

  @impl true
  def check(%{pull_request: %{ci: "success"}}), do: :pass
  def check(_facts), do: :fail

  @impl true
  def fix, do: nil
end
