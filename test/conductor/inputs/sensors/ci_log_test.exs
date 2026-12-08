defmodule Conductor.Inputs.Sensors.CILogTest do
  # conductor#341: each read of the CILog Sensor runs in its own process with a time limit
  # (guides/architecture/loop-and-state.md, section 3), so a hung or crashed read gives the caller an error answer and
  # never stops the API process that asked. Each read sends a `SensorRead` Fact to the StateKeeper, which records a
  # timeout and names the Sensor unreachable after two failed reads in a row. Not async: the test GitHost and the
  # StateKeeper are named processes.
  use ExUnit.Case, async: false

  import ExUnit.CaptureLog

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.Core.Facts.SensorRead
  alias Conductor.Core.ToDo
  alias Conductor.Inputs.Sensors.CILog
  alias Conductor.Runtime.StateKeeper
  alias Conductor.StateKeeperReads

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)

    # A test that leaves the CILog Sensor failing would put it on the Owner's list of each later test.
    on_exit(fn -> StateKeeper.update(%SensorRead{sensor: :ci_log, result: :ok}) end)
    start_supervised!(Fake)
    card = "conductor##{System.unique_integer([:positive])}"
    Fake.add_card(card)
    :ok = Fake.open_pull_request(card, "c0ffee1")
    :ok = Fake.ci_failed(card)
    {:ok, %{card: card}}
  end

  test "a read past its time limit stops, and the caller gets :timeout", %{card: card} do
    config = Application.fetch_env!(:conductor, CILog)
    Application.put_env(:conductor, CILog, timeout: 50)
    on_exit(fn -> Application.put_env(:conductor, CILog, config) end)
    test = self()

    :ok =
      Fake.put_job_logs(card, fn ->
        send(test, {:reading, self()})
        Process.sleep(:infinity)
      end)

    assert CILog.read(card) == {:error, :timeout}
    assert_received {:reading, read}
    ref = Process.monitor(read)
    assert_receive {:DOWN, ^ref, :process, ^read, _reason}
    assert StateKeeperReads.sensor_reads()[:ci_log] == %{failures: 1, result: :timeout}
  end

  test "a read that crashes gives the caller :crash, and the crash stays in Conductor's log", %{
    card: card
  } do
    :ok = Fake.put_job_logs(card, fn -> raise "Gitea is down" end)

    log = capture_log(fn -> assert CILog.read(card) == {:error, :crash} end)
    assert log =~ "The read of the CI log of #{card} crashed"
  end

  test "two failed reads make the CILog Sensor unreachable, and a read that ends clears it", %{
    card: card
  } do
    :ok = Fake.put_job_logs(card, fn -> raise "Gitea is down" end)

    capture_log(fn ->
      assert CILog.read(card) == {:error, :crash}
      assert CILog.read(card) == {:error, :crash}
    end)

    assert StateKeeperReads.sensor_reads()[:ci_log] == %{failures: 2, result: :error}
    assert [item] = ToDo.sensors(StateKeeperReads.sensor_reads(), :owner)
    assert {item.cause, item.waits_on} == {"sensor-unreachable", "the CILog Sensor cannot read"}

    :ok = Fake.put_job_logs(card, [])
    assert {:ok, _answer} = CILog.read(card)
    assert StateKeeperReads.sensor_reads()[:ci_log] == %{failures: 0, result: :ok}
  end
end
