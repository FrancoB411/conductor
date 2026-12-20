defmodule Conductor.Runtime.StateKeeper.MeasuresRecorderTest do
  # dendral/conductor#94: the Measures Sensor saves each due period once, and the StateKeeper keeps today in memory and
  # computes it at each read (conductor#581). Since conductor#537 the merge budget reads Gitea's times, not a table:
  # test/conductor/core/stops_test.exs and test/features/conductor_537_test.exs test it.
  # Not async: the StateKeeper, the test GitHost and the test Engineer are named processes.
  use ExUnit.Case, async: false

  import ExUnit.CaptureLog

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.BoardActions
  alias Conductor.Core.Facts.MeasureInputs
  alias Conductor.Inputs.MeasuresPass
  alias Conductor.Inputs.Sensors.Measures
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.StateKeeper.MeasureTable
  alias Conductor.Runtime.StateKeeper.PerformanceRecorder
  alias Conductor.Runtime.Storage.Action
  alias Conductor.Runtime.Storage.Measure
  alias Conductor.Runtime.Storage.Repo

  @t0 ~U[2026-12-02 10:00:00Z]

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    BoardActions.start_board()
  end

  defp later(seconds), do: DateTime.add(@t0, seconds)

  test "the Measures Sensor saves each due period once, and a failed read of the Git host saves nothing" do
    # Gitea merged c#1 one minute after its move into Build.
    Repo.insert!(%Action{
      card: "c#1",
      command: "move_into_build",
      reason: "r",
      result: "done",
      at: @t0
    })

    Mimic.stub(Fake, :merged_since, fn _since -> {:error, :down} end)

    log = capture_log(fn -> MeasuresPass.run(~U[2026-12-03 05:00:30Z]) end)
    assert log =~ "The Measures Sensor could not read the merges of 2026-12-02"

    # The day and the week wait for the next read.
    assert {:ok, %{measures: []}} = StateKeeper.measures("2026-12-02")
    assert {:ok, %{measures: []}} = StateKeeper.measures("2026-W48")

    # Gitea gives the merge to each read since a time before it; the Measures Sensor keeps it in each period it is in.
    merge = %{card: "c#1", merged_at: DateTime.to_iso8601(later(60)), merge_commit: "merge-1"}
    Mimic.stub(Fake, :merged_since, fn _since -> {:ok, [merge]} end)

    MeasuresPass.run(~U[2026-12-03 05:01:00Z])
    assert {:ok, %{period: "2026-12-02", measures: day}} = StateKeeper.measures("2026-12-02")
    assert %{value: 60, target: 12_600.0} = Enum.find(day, &(&1.name == "lead_time"))
    assert %{value: +0.0} = Enum.find(day, &(&1.name == "change_failure_rate"))
    assert {:ok, %{measures: [_ | _]}} = StateKeeper.measures("2026-W48")

    # A second pass saves nothing more.
    count = Repo.aggregate(Measure, :count)
    :ok = Measures.read()
    assert Repo.aggregate(Measure, :count) == count
  end

  # conductor#581: the StateKeeper keeps the newest Fact of today in memory and computes today's hours at each read.
  test "a Fact of today stays in memory, a Fact of no due period is dropped, and yesterday's Fact is no today" do
    StopsPass.run(~U[2026-12-03 15:00:00Z])
    midnight = ~U[2026-12-03 05:00:00Z]

    today = %MeasureInputs{
      period: "2026-12-03",
      from: midnight,
      to: ~U[2026-12-03 15:00:00Z],
      merges: [],
      owner_messages: []
    }

    count = Repo.aggregate(Measure, :count)

    assert StateKeeper.update(today) == :ok
    assert {:ok, %{period: "2026-12-03", hours: hours}} = StateKeeper.today()
    assert hd(hours).at == midnight
    assert length(hours) == 10

    # A Fact of a day that is neither due nor today, such as one read just before midnight, changes nothing.
    stale = %{today | period: "2026-12-01", from: ~U[2026-12-01 05:00:00Z]}
    assert StateKeeper.update(stale) == :ok
    assert {:ok, %{period: "2026-12-03", hours: ^hours}} = StateKeeper.today()
    assert Repo.aggregate(Measure, :count) == count

    # The next day, the Fact of the day before is no today: no hour until the Measures Sensor reads the new day.
    StopsPass.run(~U[2026-12-04 15:00:00Z])
    assert {:ok, %{period: "2026-12-04", hours: []}} = StateKeeper.today()
  end

  test "a chat log that cannot be read gives the Owner's messages as not measured" do
    Mimic.stub(Conductor.FakeAISession, :prompts, fn _since -> {:error, :eacces} end)

    log = capture_log(fn -> MeasuresPass.run(~U[2026-12-03 05:00:30Z]) end)
    assert log =~ "could not read the TechLead chat log"

    assert {:ok, %{measures: day}} = StateKeeper.measures("2026-12-02")
    assert %{value: "not measured"} = Enum.find(day, &(&1.name == "owner_messages_per_card"))
  end

  test "a measures table that cannot be read or written saves nothing, and the Measures Sensor logs one line" do
    StopsPass.run(~U[2026-12-03 05:00:30Z])
    # The sandbox rolls the drop back at the end of the test.
    Repo.query!("DROP TABLE measures")

    log = capture_log(fn -> :ok = Measures.read() end)
    assert log =~ "The Measures Sensor could not read the due periods"
    assert PerformanceRecorder.measures_due(~U[2026-12-03 05:00:30Z]) == :error
    assert MeasureTable.save("2026-12-02", @t0, [], @t0) == :error
  end

  test "no measure is due before the first Clock Fact, and none is saved without a Clock Fact" do
    assert {:ok, []} = PerformanceRecorder.measures_due(nil)
    assert PerformanceRecorder.record_measures(nil, nil, %{}) == {:error, nil, []}
    assert PerformanceRecorder.today(nil, nil) == {:ok, %{period: nil, hours: []}}
    assert {:ok, %{at: nil, causes: []}} = PerformanceRecorder.punch_list(nil)
  end
end
