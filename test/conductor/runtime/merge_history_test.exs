defmodule Conductor.Runtime.StateKeeper.MergeHistoryTest do
  # dendral/conductor#94: the StateKeeper records the merge history of each Card at its Clock Facts, from the Facts of
  # the test GitHost: the move into Build, the green CI and the merge. The green time lives in the table, so the merge
  # budget holds over a restart. The Measures Sensor saves each due period once, and the StateKeeper keeps today in
  # memory and computes it at each read (conductor#581).
  # Not async: the StateKeeper, the test GitHost and the test Engineer are named processes.
  use ExUnit.Case, async: false

  import Conductor.BoardActions, only: [drag_into_build: 1, reconcile: 0]
  import Ecto.Query, only: [from: 2]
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
  alias Conductor.Runtime.Storage.MergeTime
  alias Conductor.Runtime.Storage.Repo

  @t0 ~U[2026-12-02 10:00:00Z]

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    BoardActions.start_board()
  end

  defp later(seconds), do: DateTime.add(@t0, seconds)
  defp rows(card), do: Repo.all(from(row in MergeTime, where: row.card == ^card))

  test "a Card's move into Build, its green CI and its merge each get their time", %{card: card} do
    drag_into_build(card)
    StopsPass.run(@t0)
    assert [%MergeTime{build_at: @t0, green_at: nil, merged_at: nil}] = rows(card)

    Fake.open_pull_request(card, "commit-1")
    Fake.ci_passed(card)
    reconcile()
    StopsPass.run(later(60))
    StopsPass.run(later(120))
    assert [%MergeTime{green_at: green}] = rows(card)
    assert green == later(60)

    Fake.owner_merges(card)
    reconcile()
    StopsPass.run(later(300))

    assert [%MergeTime{build_at: @t0, merged_at: merged, reversible: true}] = rows(card)
    assert merged == later(300)
    # conductor#581: the table no longer writes the title, and nothing marks a failed Deploy.
    assert [%MergeTime{title: nil, deploy_failed: false}] = rows(card)
  end

  test "CI that is no longer green clears the green time, and a Card back in Draft loses its open row",
       %{card: card} do
    drag_into_build(card)
    Fake.open_pull_request(card, "commit-1")
    Fake.ci_passed(card)
    reconcile()
    StopsPass.run(@t0)
    assert [%MergeTime{green_at: @t0}] = rows(card)

    Fake.ci_failed(card)
    reconcile()
    StopsPass.run(later(60))
    assert [%MergeTime{green_at: nil}] = rows(card)

    Fake.move(card, "Draft")
    reconcile()
    StopsPass.run(later(120))
    assert rows(card) == []
  end

  test "an open row of a Card that the StateKeeper does not hold goes" do
    Repo.insert!(%MergeTime{card: "conductor#999999999", build_at: @t0})
    StopsPass.run(@t0)
    assert rows("conductor#999999999") == []
  end

  test "a merge keeps the newest 100 merges of its kind", %{card: card} do
    for n <- 1..100,
        do:
          Repo.insert!(%MergeTime{
            card: "c##{n}",
            build_at: @t0,
            merged_at: DateTime.add(@t0, -n * 60)
          })

    drag_into_build(card)
    StopsPass.run(@t0)
    Fake.open_pull_request(card, "commit-1")
    Fake.ci_passed(card)
    reconcile()
    Fake.owner_merges(card)
    reconcile()
    StopsPass.run(later(60))

    # Only merges count: the StateKeeper can still hold a Card of an earlier test in Build, with an open row.
    merges = from(row in MergeTime, where: not is_nil(row.merged_at))
    assert Repo.aggregate(merges, :count) == 100
    assert rows("c#100") == []
    assert [%MergeTime{}] = rows(card)
  end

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

  # conductor#581, conductor#619: the StateKeeper keeps the newest Fact of the tray's window in memory and computes the
  # hours of the last 24 hours at each read.
  test "the Fact of the window stays in memory while it covers the window's start, and a Fact of no due period is dropped" do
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
