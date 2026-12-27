defmodule Conductor.Inputs.SensorReads do
  @moduledoc """
  Sends the end of each read of a pull Sensor to the StateKeeper as a `SensorRead` Fact (conductor#205;
  guides/architecture/loop-and-state.md, section 3). Each pull Sensor reads on its own Poller
  (`Conductor.Inputs.PollerPass`), and the Poller's telemetry gives the end of each read: `:normal` becomes `:ok`, a
  read that the Poller stopped at its time limit becomes `:timeout`, and a read that crashed, such as on a Gitea error,
  becomes `:error`. The StateKeeper counts the failed reads in a row, and the Owner's to-do list names a Sensor with two
  or more as unreachable.

  The CILog Sensor (`Conductor.Inputs.Sensors.CILog`, conductor#341) reads on a request of the API, not on a Poller,
  and sends the `SensorRead` of each of its reads with `send_read/2`.

  The Clock gets no `SensorRead`: its only call is the one to the StateKeeper, which would get the Fact.
  """

  alias Conductor.Core.Facts.SensorRead
  alias Conductor.Runtime.StateKeeper

  require Logger

  # Each pull Sensor, by the telemetry id of its Poller.
  @sensors %{
    conductor_sensor_board: :board,
    conductor_sensor_engineers: :engineers,
    conductor_sensor_git_host: :git_host,
    conductor_sensor_measures: :measures,
    conductor_sensor_capacity: :capacity,
    conductor_sensor_ci: :ci,
    conductor_sensor_master_ci: :master_ci
  }

  @doc """
  Attaches `handle_event/4` to the end of each read of each pull Sensor. The app attaches it once at its start; a
  second call changes nothing.
  """
  @spec attach() :: :ok
  def attach do
    for {id, sensor} <- @sensors do
      event = [Periodic, id, :finished]

      case :telemetry.attach({__MODULE__, sensor}, event, &__MODULE__.handle_event/4, sensor) do
        :ok -> :ok
        {:error, :already_exists} -> :ok
      end
    end

    :ok
  end

  @doc """
  Sends the `SensorRead` Fact of one read of `sensor` that ended to the StateKeeper. A StateKeeper that does not answer
  loses the Fact, and the handler logs it: an exit here would detach the handler.
  """
  @spec handle_event([atom()], map(), map(), atom()) :: :ok
  def handle_event([Periodic, _id, :finished], _measurements, %{reason: reason}, sensor),
    do: send_read(sensor, result(reason))

  @doc """
  Sends the `SensorRead` Fact of one read of `sensor` that ended with `result` to the StateKeeper. A StateKeeper that
  does not answer loses the Fact, and this function logs it, so the Sensor that read keeps running.
  """
  @spec send_read(SensorRead.sensor(), SensorRead.result()) :: :ok
  def send_read(sensor, result) do
    StateKeeper.update(%SensorRead{sensor: sensor, result: result})
  catch
    :exit, why ->
      Logger.error("The StateKeeper got no SensorRead of the #{sensor} Sensor: #{inspect(why)}")
  end

  defp result(:normal), do: :ok
  defp result(:timeout), do: :timeout
  defp result(_crash), do: :error
end
