defmodule Conductor.Inputs.PollerPass do
  @moduledoc """
  The loops of the Sensors (guides/architecture/loop-and-state.md, sections 3 and 6; conductor#205). Each pull Sensor
  reads on its own Poller, in its own process, so a slow or failing read holds up no other Sensor:

  - `:board`: the board reconcile (`Sensors.Board.read_all/0`), which reads the pull request of each Card through the
    GitHost Sensor, every `every` (10 s).
  - `:engineers`: the state line of each Engineer (`Sensors.Engineers.read_all/0`), every `every`.
  - `:git_host`: the dependencies of the open Cards (`Sensors.GitHost.read_dependencies/0`), every `every`, only when
    the config names a roadmap repo (conductor#73).
  - `:measures`: the inputs of the Performance measures of each due day and week (`Sensors.Measures.FirstClock.read/1`,
    conductor#94), every `measures_every` (10 minutes): a period is due once, after its end. Each read first waits
    for the StateKeeper's first Clock Fact, up to 30 seconds (conductor#685). A read that fails runs again at the next
    tick, `measures_retry` later (30 s), until one succeeds (conductor#722).
  - `:capacity`: the capacity signals of the machines (`Sensors.Capacity.read/0`, conductor#669), every `capacity_every`
    (10 minutes).
  - `:clock`: the time (`Sensors.Clock.read/0`), every `clock_every` (1 s), so the StateKeeper records the Stops each
    second, and no read of another Sensor holds it.

  The Poller stops a read that runs past `timeout` (Periodic's `:timeout`), and skips a tick while the last read still
  goes. The end of each read of a pull Sensor becomes a `SensorRead` Fact (`Conductor.Inputs.SensorReads`), by the
  telemetry id of its Poller.
  """

  alias Conductor.Inputs.Sensors.Board
  alias Conductor.Inputs.Sensors.Capacity
  alias Conductor.Inputs.Sensors.Clock
  alias Conductor.Inputs.Sensors.Engineers
  alias Conductor.Inputs.Sensors.GitHost
  alias Conductor.Inputs.Sensors.Measures.FirstClock
  alias Conductor.Runtime.Poller

  # The longest wait of a Measures read for the StateKeeper's first Clock Fact, in ms (conductor#685).
  @first_clock_wait 30_000

  @doc """
  The Poller of each Sensor, with the interval and the time limit of `config`
  (`config :conductor, Conductor.Runtime.Poller`); an empty list when `config` does not enable the Pollers. The name
  and the telemetry id of each Poller is `:conductor_sensor_<sensor>`, such as `:conductor_sensor_board`.
  """
  @spec children(keyword()) :: [Supervisor.child_spec()]
  def children(config) do
    if Keyword.get(config, :enabled, false),
      do: for(sensor <- sensors(), do: child_spec(sensor, loop(sensor, config))),
      else: []
  end

  # The Sensors of this config: the GitHost Sensor reads dependencies only when the config names a roadmap repo.
  defp sensors do
    if Application.get_env(:conductor, :roadmap),
      do: [:board, :engineers, :git_host, :measures, :capacity, :clock],
      else: [:board, :engineers, :measures, :capacity, :clock]
  end

  defp loop(:clock, config),
    do: [every: Keyword.fetch!(config, :clock_every)] ++ Keyword.take(config, [:timeout])

  defp loop(:measures, config),
    do:
      [
        every: Keyword.get(config, :measures_every, 600_000),
        retry: Keyword.get(config, :measures_retry, 30_000)
      ] ++ Keyword.take(config, [:timeout])

  defp loop(:capacity, config),
    do: [every: Keyword.get(config, :capacity_every, 600_000)] ++ Keyword.take(config, [:timeout])

  defp loop(_sensor, config), do: Keyword.take(config, [:every, :timeout])

  # The Poller of `sensor`, with `opts`: `every`, `retry` and `timeout`, which
  # `Conductor.Runtime.Poller.child_spec/1` takes. Its name and its telemetry id are `telemetry_id(sensor)`.
  defp child_spec(sensor, opts) do
    opts
    |> Keyword.merge(
      run: run(sensor),
      name: telemetry_id(sensor),
      telemetry_id: telemetry_id(sensor)
    )
    |> Poller.child_spec()
  end

  defp run(:board), do: &Board.read_all/0
  defp run(:engineers), do: &Engineers.read_all/0
  defp run(:git_host), do: &GitHost.read_dependencies/0
  defp run(:measures), do: fn -> ended(FirstClock.read(@first_clock_wait)) end
  defp run(:capacity), do: fn -> ended(Capacity.read()) end
  defp run(:clock), do: &Clock.read/0

  # A failed read ends its process with the reason, so the Poller sees a failed run. The Sensor logged the reason, and a
  # `:shutdown` exit logs no crash.
  defp ended({:error, reason}), do: exit({:shutdown, reason})
  defp ended(read), do: read

  # The name and the telemetry id of the Poller of `sensor`; telemetry takes only atoms.
  defp telemetry_id(:board), do: :conductor_sensor_board
  defp telemetry_id(:engineers), do: :conductor_sensor_engineers
  defp telemetry_id(:git_host), do: :conductor_sensor_git_host
  defp telemetry_id(:measures), do: :conductor_sensor_measures
  defp telemetry_id(:capacity), do: :conductor_sensor_capacity
  defp telemetry_id(:clock), do: :conductor_sensor_clock
end
