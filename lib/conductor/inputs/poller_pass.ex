defmodule Conductor.Inputs.PollerPass do
  @moduledoc """
  The loops of the Sensors (guides/architecture/loop-and-state.md, sections 3 and 6; conductor#205). Each pull Sensor
  reads on its own Poller, in its own process, so a slow or failing read holds up no other Sensor:

  - `:board`: the board reconcile (`Sensors.Board.read_all/0`), which reads the pull request of each Card through the
    GitHost Sensor, every `every` (10 s).
  - `:engineers`: the state line of each Engineer (`Sensors.Engineers.read_all/0`), every `every`.
  - `:git_host`: the dependencies of the open Cards (`Sensors.GitHost.read_dependencies/0`), every `every`, only when
    the config names a roadmap repo (conductor#73).
  - `:measures`: the inputs of the Performance measures of each due day and week (`Sensors.Measures.read/0`,
    conductor#94), every `measures_every` (10 minutes): a period is due once, after its end. Each read first waits
    for the StateKeeper's first Clock Fact, up to 30 seconds (conductor#685).
  - `:clock`: the time (`Sensors.Clock.read/0`), every `clock_every` (1 s), so the StateKeeper records the Stops each
    second, and no read of another Sensor holds it.

  The Poller stops a read that runs past `timeout` (Periodic's `:timeout`), and skips a tick while the last read still
  goes. The end of each read of a pull Sensor becomes a `SensorRead` Fact (`Conductor.Inputs.SensorReads`), by the
  telemetry id of its Poller.
  """

  alias Conductor.Inputs.Sensors.Board
  alias Conductor.Inputs.Sensors.Clock
  alias Conductor.Inputs.Sensors.Engineers
  alias Conductor.Inputs.Sensors.GitHost
  alias Conductor.Inputs.Sensors.Measures
  alias Conductor.Runtime.Poller
  alias Conductor.Runtime.StateKeeper

  # The longest wait of a Measures read for the first Clock Fact, and the pause between two asks, in ms.
  @first_clock_wait 30_000
  @first_clock_every 100

  @doc """
  The Poller of each Sensor, with the interval and the time limit of `config`
  (`config :conductor, Conductor.Runtime.Poller`); an empty list when `config` does not enable the Pollers. The name
  and the telemetry id of each Poller is `:conductor_sensor_<sensor>`, such as `:conductor_sensor_board`.
  """
  @spec children(keyword()) :: [Supervisor.child_spec()]
  def children(config) do
    if Keyword.get(config, :enabled, false),
      do: for(sensor <- sensors(), do: child_spec(sensor, loop(sensor, config), config)),
      else: []
  end

  # One read of the Measures Sensor's loop (conductor#685). It waits until the StateKeeper has a Clock Fact, then
  # reads. Before that Fact, as after a restart of the StateKeeper, the StateKeeper gives no period, or does not answer
  # while it starts. So the read at a start is not lost, and the tray fills within a minute, not at the next read 10
  # minutes later. It waits `first_clock_wait` of `config` at most (30 seconds), then reads in any case: the
  # StateKeeper's answer then decides.
  defp read_measures(config) do
    _waited =
      Poller.wait_until(&clock/0,
        every: @first_clock_every,
        limit: Keyword.get(config, :first_clock_wait, @first_clock_wait)
      )

    Measures.read()
  end

  # `:ok` once the StateKeeper has a Clock Fact: it then gives at least the tray's window.
  defp clock do
    case StateKeeper.measures_due() do
      {:ok, [_today | _due]} -> :ok
      other -> {:error, other}
    end
  end

  # The Sensors of this config: the GitHost Sensor reads dependencies only when the config names a roadmap repo.
  defp sensors do
    if Application.get_env(:conductor, :roadmap),
      do: [:board, :engineers, :git_host, :measures, :clock],
      else: [:board, :engineers, :measures, :clock]
  end

  defp loop(:clock, config),
    do: [every: Keyword.fetch!(config, :clock_every)] ++ Keyword.take(config, [:timeout])

  defp loop(:measures, config),
    do: [every: Keyword.get(config, :measures_every, 600_000)] ++ Keyword.take(config, [:timeout])

  defp loop(_sensor, config), do: Keyword.take(config, [:every, :timeout])

  # The Poller of `sensor`, with `opts`: `every` and `timeout`, which `Conductor.Runtime.Poller.child_spec/1` takes.
  # Its name and its telemetry id are `telemetry_id(sensor)`. The read of the Measures Sensor takes `config`.
  defp child_spec(sensor, opts, config) do
    opts
    |> Keyword.merge(
      run: run(sensor, config),
      name: telemetry_id(sensor),
      telemetry_id: telemetry_id(sensor)
    )
    |> Poller.child_spec()
  end

  defp run(:board, _config), do: &Board.read_all/0
  defp run(:engineers, _config), do: &Engineers.read_all/0
  defp run(:git_host, _config), do: &GitHost.read_dependencies/0
  defp run(:measures, config), do: fn -> read_measures(config) end
  defp run(:clock, _config), do: &Clock.read/0

  # The name and the telemetry id of the Poller of `sensor`; telemetry takes only atoms.
  defp telemetry_id(:board), do: :conductor_sensor_board
  defp telemetry_id(:engineers), do: :conductor_sensor_engineers
  defp telemetry_id(:git_host), do: :conductor_sensor_git_host
  defp telemetry_id(:measures), do: :conductor_sensor_measures
  defp telemetry_id(:clock), do: :conductor_sensor_clock
end
