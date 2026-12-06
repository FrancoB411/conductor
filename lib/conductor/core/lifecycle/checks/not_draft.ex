defmodule Conductor.Core.Lifecycle.Checks.NotDraft do
  @moduledoc """
  Passes when the title of the Card's pull request does not start with `WIP:` (conductor#122): the Engineer marks a
  pull request that is not ready so, and removes the mark when it is. No Command fixes it: the Engineer removes the
  mark. A merged pull request passes it, and so does a title that the Fact does not hold (a row saved before
  conductor#122).
  """

  @behaviour Conductor.Core.Lifecycle.CheckTemplate

  # The pull request and its title.
  @impl true
  def facts, do: [:pull_request]

  @impl true
  def check(%{pull_request: %{merged: true}}), do: :pass
  def check(%{pull_request: %{title: "WIP:" <> _rest}}), do: :fail
  def check(_facts), do: :pass

  @impl true
  def fix, do: nil

  # It only reads Facts.
  @impl true
  def outside_work?, do: false
end
