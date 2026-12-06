defmodule Conductor.Core.Lifecycle.Checks.NoBlockers do
  @moduledoc """
  Passes when the GitHost lists no open Card that this Card waits on (conductor#122): the Card's `:blockers` Fact is
  empty. A Card with an open blocker stays in Draft, so no Engineer starts, and its `blocked` Stop names each blocker
  (`Conductor.Core.Stops`). No Command fixes it: the blocker closes, or the Owner removes the dependency, and the next
  walk passes it.

  With no `:blockers` Fact, it passes: a row saved before conductor#122 holds none, and the GitHost Sensor sends the
  Fact before the `Card` Fact, so no walk of a read Card misses it (`Conductor.Inputs.Sensors.GitHost`).
  """

  @behaviour Conductor.Core.Lifecycle.CheckTemplate

  # The open Cards that the Card waits on.
  @impl true
  def facts, do: [:blockers]

  @impl true
  def check(%{blockers: [_blocker | _rest]}), do: :fail
  def check(_facts), do: :pass

  @impl true
  def fix, do: nil

  # It only reads Facts.
  @impl true
  def outside_work?, do: false
end
