defmodule Conductor.Inputs.Sensors.Clock do
  @moduledoc """
  The Clock Sensor: the only module that reads the system clock (guides/architecture/boundary.md, rule 8). Every other
  module gets the time from it. It gives the time as Unix seconds, as each Sensor records a moment
  (guides/architecture/loop-and-state.md, section 3). Each second, on its own Poller, it sends the time to the
  StateKeeper as a `Clock` Fact, with `StateKeeper.update_time/1`, to the second (conductor#53, conductor#205). No read
  of another Sensor holds it. It is the only module that sets the StateKeeper's time
  (`Conductor.Check.OnlyClockUpdatesTime`).

  The API reads the time of the last `Clock` Fact from the StateKeeper (`StateKeeper.now/0`), never from the Clock
  (`Conductor.Check.StateKeeperTimeInAPI`, conductor#126). So the start sends the first `Clock` Fact right after the
  StateKeeper starts, before the work that asks for the time (`first_read/0`), also when the Pollers are off.
  """

  alias Conductor.Core.Facts.Clock
  alias Conductor.Runtime.StateKeeper

  @doc "The time now, in Unix seconds."
  @spec now() :: integer()
  def now, do: System.os_time(:second)

  @doc "Sends the time now to the StateKeeper."
  @spec read() :: :ok
  def read, do: StateKeeper.update_time(%Clock{now: DateTime.from_unix!(now())})

  @doc """
  The child of the start that sends the first `Clock` Fact: it reads once while the start waits, and runs no process.
  """
  @spec child_spec(term()) :: Supervisor.child_spec()
  def child_spec(_arg), do: %{id: __MODULE__, start: {__MODULE__, :first_read, []}}

  @doc """
  Sends the time now to the StateKeeper when the config turns it on (`first_read`), and starts no process. The tests
  turn it off: each test sends its own `Clock` Fact inside its own sandbox.
  """
  @spec first_read() :: :ignore
  def first_read do
    if Application.fetch_env!(:conductor, __MODULE__)[:first_read], do: :ok = read()
    :ignore
  end
end
