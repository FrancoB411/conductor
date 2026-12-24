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
  alias Conductor.Core.Facts.DeployFailed
  alias Conductor.Core.Facts.MeasureInputs
  alias Conductor.Inputs.MeasuresPass
  alias Conductor.Inputs.Sensors.Measures
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.StateKeeper.ActionTable
  alias Conductor.Runtime.StateKeeper.FailedDeployTable
  alias Conductor.Runtime.StateKeeper.MeasureTable
  alias Conductor.Runtime.StateKeeper.PerformanceRecorder
  alias Conductor.Runtime.StateKeeper.StopTable
  alias Conductor.Runtime.Storage.Action
  alias Conductor.Runtime.Storage.FailedDeploy
  alias Conductor.Runtime.Storage.Measure
  alias Conductor.Runtime.Storage.Repo

  @t0 ~U[2026-12-02 10:00:00Z]

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    BoardActions.start_board()
  end

  defp later(seconds), do: DateTime.add(@t0, seconds)

  test "the Measures Sensor saves each due period once, and a failed read of the Git host saves nothing" do
    # Gitea merged c#1 one minute after the start of its Engineer.
    Repo.insert!(%Action{
      card: "c#1",
      command: "start_engineer",
      reason: "r",
      result: "done",
      at: @t0
    })

    Mimic.stub(Fake, :merged_since, fn _since -> {:error, :down} end)

    :ok = StopsPass.run(~U[2026-12-03 05:00:30Z])
    log = capture_log(fn -> assert Measures.read() == {:error, :down} end)
    assert log =~ "The Measures Sensor could not read the merges since 2026-11-23"

    # The day and the week wait for the next read.
    assert {:ok, %{measures: []}} = StateKeeper.measures("2026-12-02")
    assert {:ok, %{measures: []}} = StateKeeper.measures("2026-W48")

    # Gitea gives the merge to each read since a time before it; the Measures Sensor keeps it in each period it is in.
    merge = %{card: "c#1", merged_at: DateTime.to_iso8601(later(60)), merge_commit: "merge-1"}
    Mimic.stub(Fake, :merged_since, fn _since -> {:ok, [merge]} end)

    MeasuresPass.run(~U[2026-12-03 05:01:00Z])
    assert {:ok, %{period: "2026-12-02", measures: day}} = StateKeeper.measures("2026-12-02")
    assert %{value: 60, target: 9000.0} = Enum.find(day, &(&1.name == "build_to_merge"))
    assert %{value: +0.0} = Enum.find(day, &(&1.name == "change_failure_rate"))
    assert {:ok, %{measures: [_ | _]}} = StateKeeper.measures("2026-W48")

    # A second pass saves nothing more.
    count = Repo.aggregate(Measure, :count)
    :ok = Measures.read()
    assert Repo.aggregate(Measure, :count) == count
  end

  # conductor#733: "Cards done per day" reads the count of each saved day under both of its names.
  test "each full day of the last month has its count, from its old name, its new name and its real hours" do
    # Before the first Clock Fact no day is known.
    assert StateKeeper.cards_per_day() == {:ok, []}

    # Summer time ended on Sun 2026-11-01, a day of 25 hours. 40 Cards in it are 1.6 per hour.
    save_day(~D[2026-11-01], "cards_merged", 1.6)
    save_day(~D[2026-11-02], "cards_merged", 0.79)
    save_day(~D[2026-11-03], "deploy_frequency", 20.0)
    save_day(~D[2026-11-04], "cards_merged", 0.0)
    # Another measure of a day is no count of it, and a week is no day.
    save_day(~D[2026-11-05], "delays", 3)
    # A day before the month.
    save_day(~D[2026-10-20], "cards_merged", 1.0)

    :ok = StopsPass.run(~U[2026-11-20 15:00:00Z])
    assert {:ok, days} = StateKeeper.cards_per_day()
    assert Enum.map(days, & &1.day) == Enum.to_list(Date.range(~D[2026-10-22], ~D[2026-11-19]))

    assert for(%{cards: n, day: day} when n != nil <- days, do: {day, n}) == [
             {~D[2026-11-01], 40},
             {~D[2026-11-02], 19},
             {~D[2026-11-03], 20},
             {~D[2026-11-04], 0}
           ]
  end

  test "a day of 23 hours gives the whole count of that day" do
    # Summer time started on Sun 2026-03-08. 41 Cards in 23 hours are 1.78 per hour.
    day = ~D[2026-03-08]
    saved = %{day => %{"cards_merged" => 1.78}}
    assert Conductor.Core.Measures.cards_per_day([day], saved) == [%{day: day, cards: 41}]
  end

  test "a failed read of the saved days gives an error" do
    :ok = StopsPass.run(~U[2026-11-20 15:00:00Z])
    # The sandbox rolls the drop back at the end of the test.
    Repo.query!("DROP TABLE measures")

    log =
      capture_log(fn -> assert StateKeeper.cards_per_day() == {:error, :read_failed} end)

    assert log =~ "read the measures of 29 days"
  end

  defp save_day(day, name, value) do
    measure = %{name: name, value: value, goal: "Speed", target: 2}
    from = Conductor.Core.OwnerTime.start_of_day(day)
    :ok = MeasureTable.save(Date.to_iso8601(day), from, [measure], from)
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
          do: %{
            card: "c##{i}",
            merged_at: DateTime.add(from, i * 1700),
            commit: "merge-#{i}",
            ci: "success",
            jobs: %{}
          }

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

  # conductor#671: the StateKeeper keeps each failed Deploy in Conductor's own record, for the change failure rate.
  describe "the record of the failed Deploys" do
    setup do
      # The StateKeeper of the tests forgets the failed Deploy at the end of each test.
      on_exit(fn -> StateKeeper.update(%DeployFailed{}) end)
    end

    test "Zero: a Fact with no commit, and a Fact before the first Clock Fact, write nothing" do
      assert PerformanceRecorder.record_failed_deploy(%DeployFailed{}, @t0) == :ok

      assert PerformanceRecorder.record_failed_deploy(%DeployFailed{commit: "a"}, nil) == :ok
      assert FailedDeployTable.since(~U[2026-01-01 00:00:00Z]) == {:ok, []}
    end

    test "One: the same failure at each check gives one row, with the time and the step of the first" do
      failed = %DeployFailed{commit: "a", step: "smoke test", error: "e", log_tail: ""}
      StopsPass.run(@t0)
      :ok = StateKeeper.update(failed)
      StopsPass.run(later(60))
      :ok = StateKeeper.update(%{failed | step: "build"})

      assert [%{commit: "a", step: "smoke test", at: @t0}] = Repo.all(FailedDeploy)
    end

    test "Many and Boundaries: a good Deploy keeps the rows, and a row older than 30 days goes at the next write" do
      assert FailedDeployTable.write("old", "build", DateTime.add(@t0, -31, :day)) == :ok
      assert FailedDeployTable.write("month", "build", DateTime.add(@t0, -30, :day)) == :ok
      StopsPass.run(@t0)
      :ok = StateKeeper.update(%DeployFailed{commit: "a", step: "build", log_tail: ""})
      :ok = StateKeeper.update(%DeployFailed{})

      assert {:ok, commits} = FailedDeployTable.since(~U[2026-01-01 00:00:00Z])
      assert Enum.sort(commits) == ["a", "month"]
      # The start of the period is in it.
      assert FailedDeployTable.since(@t0) == {:ok, ["a"]}
      assert FailedDeployTable.since(later(1)) == {:ok, []}
    end

    test "Exceptions: a table that cannot be read or written logs one line, and the to-do list still gets the failure" do
      StopsPass.run(@t0)
      # The sandbox rolls the drop back at the end of the test.
      Repo.query!("DROP TABLE failed_deploys")

      log =
        capture_log(fn ->
          assert StateKeeper.update(%DeployFailed{commit: "a", step: "build", log_tail: ""}) ==
                   :ok

          assert FailedDeployTable.since(@t0) == :error
        end)

      assert log =~ "could not record the failed Deploy of a"
      assert log =~ "could not read the failed Deploys"
      assert {:ok, items} = StateKeeper.to_do(:tech_lead)
      assert Enum.any?(items, &(&1[:commit] == "a"))
    end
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

    log = capture_log(fn -> assert Measures.read() == {:error, :read_failed} end)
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
