defmodule Conductor.Runtime.StateKeeper.MeasuresRecorderTest do
  # dendral/conductor#94: the Measures Sensor saves each due period once, and the StateKeeper keeps today in memory and
  # computes it at each read (conductor#581). Since conductor#537 the merge budget reads Gitea's times, not a table:
  # test/conductor/core/stops_test.exs and test/features/conductor_537_test.exs test it.
  # Not async: the StateKeeper, the test GitHost and the test Engineer are named processes.
  use ExUnit.Case, async: false
  use Mimic

  import ExUnit.CaptureLog

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.BoardActions
  alias Conductor.Core.Facts.MeasureInputs
  alias Conductor.Inputs.MeasuresPass
  alias Conductor.Inputs.Sensors.Measures
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.StateKeeper.ActionTable
  alias Conductor.Runtime.StateKeeper.MeasureTable
  alias Conductor.Runtime.StateKeeper.PerformanceRecorder
  alias Conductor.Runtime.StateKeeper.StopTable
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

  # conductor#581, conductor#619: the StateKeeper keeps the newest Fact of the tray's window in memory. It computes the
  # hours of the last 24 hours at each read.
  test "the Fact of the window stays while it covers the window's start, and a Fact of no due period is dropped" do
    StopsPass.run(~U[2026-12-03 15:00:00Z])
    from = ~U[2026-12-02 16:00:00Z]

    today = %MeasureInputs{
      period: "last-24-hours",
      from: from,
      to: ~U[2026-12-03 15:00:00Z],
      merges: [],
      owner_messages: []
    }

    count = Repo.aggregate(Measure, :count)

    assert StateKeeper.update(today) == :ok
    assert {:ok, %{period: "last-24-hours", hours: hours}} = StateKeeper.today()
    assert hd(hours).at == from
    assert length(hours) == 24

    # A Fact of a day that is neither due nor the window, such as one of an old read, changes nothing.
    stale = %{today | period: "2026-12-01", from: ~U[2026-12-01 05:00:00Z]}
    assert StateKeeper.update(stale) == :ok
    assert {:ok, %{period: "last-24-hours", hours: ^hours}} = StateKeeper.today()
    assert Repo.aggregate(Measure, :count) == count

    # At the next hour, before the Measures Sensor reads the new window, the kept Fact still covers its start.
    StopsPass.run(~U[2026-12-03 16:05:00Z])
    assert {:ok, %{hours: next}} = StateKeeper.today()
    assert hd(next).at == ~U[2026-12-02 17:00:00Z]
    assert length(next) == 24

    # A day later the kept Fact ends before the window starts: no hour until the Measures Sensor reads the window.
    StopsPass.run(~U[2026-12-04 15:00:00Z])
    assert {:ok, %{period: "last-24-hours", hours: []}} = StateKeeper.today()
  end

  # conductor#619, the rule "Each page load does a bounded amount of work" (conductor#603): the tray of 24 hours of 50
  # merges reads each table once. The compute of the hours reads no table.
  test "the tray of 24 hours of 50 merges reads each table of the StateKeeper once" do
    now = ~U[2026-12-03 15:00:00Z]
    StopsPass.run(now)
    from = ~U[2026-12-02 16:00:00Z]

    merges =
      for i <- 1..50,
          do: %{card: "c##{i}", merged_at: DateTime.add(from, i * 1700), ci: "success"}

    today = %MeasureInputs{
      period: "last-24-hours",
      from: from,
      to: now,
      merges: merges,
      owner_messages: []
    }

    assert StateKeeper.update(today) == :ok

    # The StateKeeper reads in its own process, so Mimic counts the reads of each process.
    Mimic.set_mimic_global(%{})
    Mimic.expect(ActionTable, :starts, 1, &Mimic.call_original(ActionTable, :starts, [&1]))
    Mimic.expect(StopTable, :of_cards, 1, &Mimic.call_original(StopTable, :of_cards, [&1]))

    Mimic.expect(
      StopTable,
      :delayed_between,
      1,
      &Mimic.call_original(StopTable, :delayed_between, [&1, &2])
    )

    assert {:ok, %{hours: hours}} = StateKeeper.today()
    assert length(hours) == 24

    merged = for hour <- hours, m <- hour.measures, m.name == "cards_merged", do: m.value
    assert Enum.sum(merged) == 50

    Mimic.verify!()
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
