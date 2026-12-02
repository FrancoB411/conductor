defmodule Conductor.Core.Lifecycle.CheckSteps.MovedIntoBuild do
  @moduledoc "Passes when the Owner has moved the Card out of Draft, into Build or a later column. No Command fixes it."

  @behaviour Conductor.Core.Lifecycle.CheckStep

  # The Board column.
  @impl true
  def facts, do: [:column]

  @impl true
  def check(%{column: column}) when column in ["Build", "Review", "Done"], do: :pass
  def check(_facts), do: :fail

  @impl true
  def fix, do: nil
end
