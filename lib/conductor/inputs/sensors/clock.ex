defmodule Conductor.Inputs.Sensors.Clock do
  @moduledoc """
  The Clock Sensor: the only module that reads the system clock (guides/architecture/boundary.md, rule 8). Every other
  module gets the time from it. It gives the time as Unix seconds, as each Sensor records a moment
  (guides/architecture/loop-and-state.md, section 3).
  """

  # shortcut: the API reads the Clock when a request needs the time, such as a grant's time limit (conductor#72);
  # upgrade: the Clock ticks each second and sends the time to the StateKeeper as an Update
  # (guides/architecture/loop-and-state.md).

  @doc "The time now, in Unix seconds."
  @spec now() :: integer()
  def now, do: System.os_time(:second)
end
