defmodule Conductor.Inputs.StopsPass do
  @moduledoc """
  The Stop part of one Poller pass at a fixed time, for the tests of conductor#53: the Engineers Sensor reads each state
  line, then the Clock sends the time. `Conductor.Inputs.PollerPass` reads the system clock, so the tests use this
  pass. It lives in the boundary of the Sensors, as `test/support/stops.ex` lives in the boundary of the StateKeeper, so
  the Sensors export nothing for the tests (docs/decisions/0016-no-test-helpers-in-lib.md).
  """

  alias Conductor.Core.Facts.Clock
  alias Conductor.Inputs.Sensors.Engineers
  alias Conductor.Runtime.StateKeeper

  @doc """
  Runs the pass at `now`. The StateKeeper writes the Stops after its reply to the Clock Fact, so the call waits for the
  writes: no write runs after the test's sandbox ends, and the log lines of the writes fall inside the caller's
  `capture_log/1`.
  """
  @spec run(DateTime.t()) :: :ok
  def run(now) do
    :ok = Engineers.read_all()
    :ok = StateKeeper.update_time(%Clock{now: now})
    _state = :sys.get_state(StateKeeper)
    :ok
  end
end
