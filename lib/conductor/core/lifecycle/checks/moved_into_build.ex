defmodule Conductor.Core.Lifecycle.Checks.MovedIntoBuild do
  @moduledoc """
  Passes when the Owner has moved the Card out of Draft: the Card has the `:approved` Fact, which
  `Conductor.Core.Approval.approve/1` alone records (conductor#560). The Check holds no list of columns, so it asks the
  question no second time. No Command fixes it.
  """

  @behaviour Conductor.Core.Lifecycle.CheckTemplate

  # The Owner's approval.
  @impl true
  def facts, do: [:approved]

  @impl true
  def check(%{approved: _approved}), do: :pass
  def check(_facts), do: :fail

  @impl true
  def fix, do: nil

  # It only reads Facts.
  @impl true
  def outside_work?, do: false
end
