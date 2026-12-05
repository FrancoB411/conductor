defmodule Conductor.Core.Lifecycle.Checks.PullRequestOpen do
  @moduledoc """
  Passes when the Card has a pull request. The Engineer opens it, so no fix Command: the CommandPicker starts the
  Engineer of every Card in Build, whatever Check stops its walk (conductor#103), and Conductor waits.
  """

  @behaviour Conductor.Core.Lifecycle.CheckTemplate

  # The pull request and its number.
  @impl true
  def facts, do: [:pull_request]

  @impl true
  def check(%{pull_request: %{number: number}}) when is_integer(number), do: :pass
  def check(_facts), do: :fail

  @impl true
  def fix, do: nil

  # It only reads Facts.
  @impl true
  def outside_work?, do: false
end
