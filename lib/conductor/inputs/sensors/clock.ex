defmodule Conductor.Inputs.Sensors.Clock do
  @moduledoc """
  The Clock Sensor: the only module that reads the system clock (guides/architecture/boundary.md, rule 8). Every other
  module gets the time from it. It gives the time as Unix seconds, as each Sensor records a moment
  (guides/architecture/loop-and-state.md, section 3). Each second, on its own Poller, it sends the time to the
  StateKeeper as a `Clock` Fact, with `StateKeeper.update_time/1`, to the second (conductor#53, conductor#205). No read
  of another Sensor holds it. It is the only module that sets the StateKeeper's time
  (`Conductor.Check.OnlyClockUpdatesTime`).
  """

  # shortcut: [sc-d15cb6e9] the API reads the Clock when a request needs the time, such as a grant's time limit
  # (ADR 0034); the upgrade path is the API reads the time of the last `Clock` Fact from the StateKeeper
  # (guides/architecture/loop-and-state.md), conductor#126

  alias Conductor.Core.Facts.Clock
  alias Conductor.Runtime.StateKeeper

  @doc "The time now, in Unix seconds."
  @spec now() :: integer()
  def now, do: System.os_time(:second)

  @doc "Sends the time now to the StateKeeper."
  @spec read() :: :ok
  def read, do: StateKeeper.update_time(%Clock{now: DateTime.from_unix!(now())})
end
