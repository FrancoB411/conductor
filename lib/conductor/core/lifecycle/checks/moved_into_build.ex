defmodule Conductor.Core.Lifecycle.Checks.MovedIntoBuild do
  @moduledoc "Passes when the Owner has moved the Card out of Draft, into Build or a later column. No Command fixes it."

  @behaviour Conductor.Core.Lifecycle.CheckTemplate

  # The Board column.
  @impl true
  def facts, do: [:column]

  @impl true
  def check(%{column: column}) when column in ["Build", "Review", "Done"], do: :pass
  def check(_facts), do: :fail

  @impl true
  def fix, do: nil

  # It only reads Facts.
  @impl true
  def outside_work?, do: false
end
