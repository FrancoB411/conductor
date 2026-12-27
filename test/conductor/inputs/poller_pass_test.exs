defmodule Conductor.Inputs.PollerPassTest do
  @moduledoc """
  Each Sensor reads on its own Poller (conductor#205): the board reconcile, the Engineers Sensor and the Clock Sensor
  each send their Facts, so the StateKeeper records the Stops of each Card (conductor#53).
  """

  # Not async: the StateKeeper, the test GitHost and the test Engineer are named processes.
  use ExUnit.Case, async: false

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.BoardActions
  alias Conductor.FakeAISession
  alias Conductor.Inputs.HookPass
  alias Conductor.Inputs.PollerPass
  alias Conductor.Inputs.SensorLoops
  alias Conductor.Inputs.SensorReads
  alias Conductor.Runtime.StateKeeper.Stops
  alias Conductor.Runtime.Storage.Stop
  alias Conductor.StateKeeperReads
  alias Periodic.Test

  # Tue 2026-12-01, 00:13 AM EST: the Engineer ends its turn.
  @at ~U[2026-12-01 05:13:00Z]

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    BoardActions.start_board()
  end

  test "each loop reads its Sensor: the Board, the running Engineers and the time, and the StateKeeper records the Stop",
       %{
         card: card
       } do
    # The Owner drags the Card into Build, and its Engineer runs: only the Board Sensor reads the move.
    Fake.move(card, "Build")
    FakeAISession.start(card, "The first prompt.")

    # One tick of a loop. The Board loop ticks twice, and a loop starts once in a test.
    tick = fn loop -> assert Test.sync_tick(loop) == {:ok, :normal} end
    board = SensorLoops.start(:board, 5_000)
    tick.(board)

    # The Commands that the move picked run, so the Card is no longer in the state "Conductor acts" (conductor#492).
    Oban.drain_queue(queue: :default)
    # The Engineer ends its turn: its Stop hook reaches the API (conductor#121).
    HookPass.send(card, "Stop", @at, %{"last_assistant_message" => "Done."})

    # The next Board read names no pull request since the hook, so the idle Engineer waits on a person (conductor#542).
    tick.(board)
    for sensor <- [:engineers, :clock], do: tick.(SensorLoops.start(sensor, 5_000))

    _state = :sys.get_state(Conductor.Runtime.StateKeeper)

    assert StateKeeperReads.stage(card) == :build

    # An idle Engineer of a Card in Build with no pull request waits for a person: the TechLead (conductor#121,
    # conductor#650).
    assert [%Stop{cause: "tech-lead-decision", began_at: @at, ended_at: nil}] =
             stops(card)
  end

  test "the app starts one loop for each Sensor, with its interval and its time limit, only when config enables it" do
    config = [
      enabled: true,
      every: 10_000,
      clock_every: 1_000,
      measures_every: 600_000,
      capacity_every: 600_000,
      timeout: 60_000
    ]

    assert PollerPass.children(Keyword.put(config, :enabled, false)) == []

    loops =
      for %{id: id, start: {Periodic, :start_link, [opts]}} <- PollerPass.children(config),
          do: {id, Map.new(Keyword.take(opts, [:every, :timeout, :on_overlap, :telemetry_id]))}

    # config/test.exs names no roadmap repo, so the GitHost Sensor reads no dependencies.
    assert loops == [
             conductor_sensor_board: %{
               every: 10_000,
               timeout: 60_000,
               on_overlap: :ignore,
               telemetry_id: :conductor_sensor_board
             },
             conductor_sensor_engineers: %{
               every: 10_000,
               timeout: 60_000,
               on_overlap: :ignore,
               telemetry_id: :conductor_sensor_engineers
             },
             # The Measures Sensor reads every 10 minutes (conductor#94), and 30 seconds after a failed read
             # (conductor#722): its Poller ticks every 30 seconds, and skips the ticks between two reads.
             conductor_sensor_measures: %{
               every: 30_000,
               timeout: 60_000,
               on_overlap: :ignore,
               telemetry_id: :conductor_sensor_measures
             },
             # The Capacity Sensor reads every 10 minutes (conductor#669).
             conductor_sensor_capacity: %{
               every: 600_000,
               timeout: 60_000,
               on_overlap: :ignore,
               telemetry_id: :conductor_sensor_capacity
             },
             # The CI Sensor reads every 10 minutes, for at most 5 seconds (conductor#670).
             conductor_sensor_ci: %{
               every: 600_000,
               timeout: 5_000,
               on_overlap: :ignore,
               telemetry_id: :conductor_sensor_ci
             },
             # The MasterCI Sensor reads every 30 seconds (conductor#777).
             conductor_sensor_master_ci: %{
               every: 30_000,
               timeout: 60_000,
               on_overlap: :ignore,
               telemetry_id: :conductor_sensor_master_ci
             },
             conductor_sensor_clock: %{
               every: 1_000,
               timeout: 60_000,
               on_overlap: :ignore,
               telemetry_id: :conductor_sensor_clock
             }
           ]

    assert Application.fetch_env!(:conductor, Conductor.Runtime.Poller)[:clock_every] == 1_000
  end

  test "a roadmap repo in config adds the loop of the GitHost Sensor's dependencies" do
    roadmap = Application.get_env(:conductor, :roadmap)

    Application.put_env(:conductor, :roadmap,
      repo: "dendral/conductor",
      branch: "roadmap",
      path: "ROADMAP-GRAPH.md"
    )

    on_exit(fn -> Application.put_env(:conductor, :roadmap, roadmap) end)

    ids =
      for %{id: id} <-
            PollerPass.children(enabled: true, every: 10_000, clock_every: 1_000, timeout: 60_000),
          do: id

    assert :conductor_sensor_git_host in ids
  end

  # conductor#722: the Measures Sensor had a Poller and no `SensorRead`, so nobody saw its failed reads.
  test "each pull Sensor but the Clock reports the end of each read" do
    roadmap = Application.get_env(:conductor, :roadmap)
    # With a roadmap repo in config, the app starts the Poller of each Sensor.
    Application.put_env(:conductor, :roadmap, repo: "conductor")
    on_exit(fn -> Application.put_env(:conductor, :roadmap, roadmap) end)

    pollers =
      for %{start: {Periodic, :start_link, [opts]}} <-
            PollerPass.children(enabled: true, every: 10_000, clock_every: 1_000),
          do: opts[:telemetry_id]

    reported =
      for %{id: {SensorReads, _sensor}, event_name: [Periodic, id, :finished]} <-
            :telemetry.list_handlers([Periodic]),
          do: id

    assert :conductor_sensor_clock in pollers
    assert Enum.sort(reported) == Enum.sort(pollers -- [:conductor_sensor_clock])
  end

  test "a read of the Measures Sensor that the Poller stops at its time limit is a :timeout SensorRead" do
    # The StateKeeper has no Clock Fact, so the read waits for one until the Poller stops it.
    loop = SensorLoops.start(:measures, 10)
    assert Test.sync_tick(loop) == {:ok, :timeout}
    _state = :sys.get_state(loop)
    assert StateKeeperReads.sensor_reads()[:measures] == %{failures: 1, result: :timeout}
  end

  test "a second attach changes nothing: each pull Sensor keeps one handler" do
    handlers = fn ->
      for id <- [:conductor_sensor_board, :conductor_sensor_engineers, :conductor_sensor_git_host],
          do: length(:telemetry.list_handlers([Periodic, id, :finished]))
    end

    before = handlers.()

    assert :ok = SensorReads.attach()
    assert handlers.() == before
    assert before == [1, 1, 1]
  end

  test "a StateKeeper that does not answer loses the SensorRead Fact, and the handler stays attached" do
    log =
      ExUnit.CaptureLog.capture_log(fn ->
        :ok = Supervisor.terminate_child(Conductor.WorkSupervisor, Conductor.Runtime.StateKeeper)

        try do
          assert :ok =
                   SensorReads.handle_event(
                     [Periodic, :conductor_sensor_board, :finished],
                     %{},
                     %{reason: :normal},
                     :board
                   )
        after
          {:ok, _pid} =
            Supervisor.restart_child(Conductor.WorkSupervisor, Conductor.Runtime.StateKeeper)
        end
      end)

    assert log =~ "The StateKeeper got no SensorRead of the board Sensor"
  end

  # The Stops of `card`, from a read that must not fail.
  defp stops(card) do
    {:ok, stops} = Stops.of_card(card)
    stops
  end
end
