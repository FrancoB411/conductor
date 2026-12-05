defmodule Conductor.Core.Lifecycle.Checks.CIGreen do
  @moduledoc """
  Passes when CI passed on the Card's pull request. CIEnded comes before it, so it fails only when CI ended red. Its fix
  Command tells the Card's Engineer that CI ended red on the newest commit (`:tell_engineer`, conductor#66).
  """

  @behaviour Conductor.Core.Lifecycle.CheckTemplate

  # The CI result of the pull request.
  @impl true
  def facts, do: [:pull_request]

  @impl true
  def check(%{pull_request: %{ci: "success"}}), do: :pass
  def check(_facts), do: :fail

  @impl true
  def fix, do: :tell_engineer

  # It only reads Facts.
  @impl true
  def outside_work?, do: false
end
