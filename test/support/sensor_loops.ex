defmodule Conductor.Inputs.SensorLoops do
  @moduledoc """
  Starts one Poller of the app's Sensors (`Conductor.Inputs.PollerPass`, conductor#205) for a test, in manual mode, so
  the test ticks it with `Periodic.Test`. It lives in the boundary of the Sensors, as `test/support/stops_pass.ex`
  does, so the Sensors export nothing for the tests (docs/decisions/0016-no-test-helpers-in-lib.md).
  """

  import ExUnit.Callbacks, only: [start_supervised!: 1]

  alias Conductor.Inputs.PollerPass

  @doc """
  Starts the app's Poller of `sensor`, such as `:board`, with the time limit `timeout` and a name of its own, and gives
  the name. Its telemetry id stays the app's, so the app's handler sends the `SensorRead` Fact of each read.
  """
  @spec start(atom(), pos_integer()) :: GenServer.name()
  def start(sensor, timeout) do
    config = [
      enabled: true,
      every: 10_000,
      clock_every: 10_000,
      timeout: timeout,
      ci_timeout: timeout
    ]

    id = :"conductor_sensor_#{sensor}"
    [poller] = for %{id: ^id} = poller <- PollerPass.children(config), do: poller
    %{start: {Periodic, :start_link, [opts]}} = poller
    name = {:global, {__MODULE__, sensor, make_ref()}}

    start_supervised!(%{
      poller
      | start: {Periodic, :start_link, [Keyword.merge(opts, name: name, mode: :manual)]}
    })

    name
  end
end
