defmodule Conductor.Features.Conductor205Test do
  # dendral/conductor#205: each pull Sensor reads on its own Poller, with a time limit, and the Clock ticks on its own
  # 1-second Poller. The test starts each loop of the app (`Conductor.Inputs.PollerPass.children/1`) in manual mode,
  # with a name of its own, and ticks it with `Periodic.Test`. The telemetry id of each loop is the app's, so the app's
  # handler sends the `SensorRead` Fact of each read to the StateKeeper. The Owner reads the to-do Query through the
  # real Endpoint.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper, the test GitHost and the test Engineer are named processes.
  use Cabbage.Feature, async: false, file: "conductor-205.feature"

  # The failed reads of the Board Sensor log their crash.
  @moduletag :capture_log

  import Conductor.Test.APIRequests, only: [as: 3]
  import Phoenix.ConnTest

  require Periodic.Test

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.BoardActions
  alias Conductor.Core.Facts.SensorRead
  alias Conductor.Inputs.SensorLoops
  alias Conductor.Runtime.StateKeeper
  alias Conductor.StateKeeperReads
  alias Conductor.Test.LinuxUserHeader

  @endpoint ConductorWeb.Endpoint

  # The time limit of a read in this test, and the time that the slow GitHost takes for a read, in milliseconds.
  @limit 300
  @slow 2_000
  # The telemetry id of the Board Sensor's Poller (`Conductor.Inputs.PollerPass.children/1`).
  @board_id :conductor_sensor_board

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    {:ok, board} = BoardActions.start_board()

    # A test that leaves the Board Sensor failing would put it on the Owner's list of each later test.
    on_exit(fn -> StateKeeper.update(%SensorRead{sensor: :board, result: :ok}) end)

    {:ok, Map.put(board, :conn, build_conn())}
  end

  # Ticks the loop `name`, and waits until its scheduler has sent the `SensorRead` Fact of the read.
  defp sync_tick(name) do
    result = Periodic.Test.sync_tick(name)
    _state = :sys.get_state(name)
    _state = :sys.get_state(StateKeeper)
    result
  end

  # Scenario: A slow Gitea read does not hold the Clock

  defgiven ~r/^a GitHost read that takes longer than its time limit\z/, _, _context do
    Periodic.Test.observe(@board_id)
    Fake.slow_cards_in(@slow)

    {:ok,
     %{
       board: SensorLoops.start(:board, @limit),
       engineers: SensorLoops.start(:engineers, @limit),
       clock: SensorLoops.start(:clock, @limit)
     }}
  end

  defwhen ~r/^the Poller runs\z/, _, %{board: board, engineers: engineers, clock: clock} do
    # The Board Sensor's read starts, and waits on the slow GitHost; the Clock and the Engineers tick meanwhile.
    :ok = Periodic.Test.tick(board)
    Periodic.Test.assert_periodic_event(@board_id, :started, %{job: job})

    started = System.monotonic_time(:millisecond)
    before = DateTime.from_unix!(System.os_time(:second))
    assert {:ok, :normal} = sync_tick(clock)
    assert {:ok, :normal} = sync_tick(engineers)
    took = System.monotonic_time(:millisecond) - started

    {:ok, %{job: job, took: took, before: before, now: StateKeeperReads.now()}}
  end

  defthen ~r/^the read stops with a timeout Fact, and the Clock and the Engineers Sensor send their Facts on time\z/,
          _,
          %{board: board, job: job, took: took, before: before, now: now} do
    # The Clock and the Engineers sent their Facts while the Board Sensor's read still waited on the GitHost.
    assert took < @slow
    refute_received {Periodic.Test, @board_id, :finished, _metadata, _time}
    # The StateKeeper's time comes from this tick of the Clock, not from an earlier Clock Fact.
    assert DateTime.compare(now, before) != :lt
    assert StateKeeperReads.sensor_reads()[:engineers] == %{failures: 0, result: :ok}

    # The read passes its time limit: the Poller stops it, and the StateKeeper gets its timeout Fact.
    assert_receive {Periodic.Test, @board_id, :finished, %{job: ^job, reason: :timeout}, _time},
                   @slow

    _state = :sys.get_state(board)
    assert StateKeeperReads.sensor_reads()[:board] == %{failures: 1, result: :timeout}
    :ok
  end

  # Scenario: Two failed reads make a Sensor unreachable

  defgiven ~r/^the Board Sensor fails two reads in a row\z/, _, _context do
    Fake.fail_cards_in(:gitea_down)
    board = SensorLoops.start(:board, @limit)
    assert {:ok, :normal} = sync_tick(SensorLoops.start(:engineers, @limit))
    assert {:ok, {{:badmatch, {:error, :gitea_down}}, _stack}} = sync_tick(board)
    {:ok, %{board: board}}
  end

  defwhen ~r/^the second read fails\z/, _, %{board: board} do
    assert {:ok, {{:badmatch, {:error, :gitea_down}}, _stack}} = sync_tick(board)
    :ok
  end

  defthen ~r/^the StateKeeper records the Board Sensor as unreachable, and the Owner sees it in the to-do list\z/,
          _,
          %{conn: conn} do
    assert StateKeeperReads.sensor_reads()[:board] == %{failures: 2, result: :error}

    owner = as(conn, LinuxUserHeader.owner(), nil)

    assert %{"role" => "owner", "items" => items} =
             json_response(get(owner, "/api/queries/to_do"), 200)

    assert [item] = for(%{"cause" => "sensor-unreachable"} = item <- items, do: item)

    assert %{
             "card" => nil,
             "sensor" => "board",
             "result" => "error",
             "failures" => 2,
             "waits_on" => "the Board Sensor cannot read"
           } = item

    # The Engineers Sensor reads well: the list does not name it.
    refute Enum.any?(items, &(&1["sensor"] == "engineers"))
    :ok
  end
end
