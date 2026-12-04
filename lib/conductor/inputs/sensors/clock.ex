defmodule Conductor.Inputs.Sensors.Clock do
  @moduledoc """
  Reads the system clock, the only module that does (guides/architecture/boundary.md, rule 8), and sends the time to
  the StateKeeper as a `Clock` Fact, to the second, at the end of each Poller pass (conductor#53).
  """

  alias Conductor.Core.Facts.Clock
  alias Conductor.Runtime.StateKeeper

  @doc "Sends the time now to the StateKeeper."
  @spec read() :: :ok
  def read, do: StateKeeper.update(%Clock{now: DateTime.truncate(DateTime.utc_now(), :second)})
end
