defmodule ConductorWeb.ProgressRowsTest do
  @moduledoc """
  The Progress page (conductor#182) puts what its Queries read into the words and colors of its parts
  (`ConductorWeb.ProgressRows`, `ConductorWeb.ProgressMeasures`), and draws each data state of its approved design.
  The visual test (`test/visual/progress.spec.mjs`) compares the pictures of the same states in a browser, under the
  e2e tag only; this test draws them in every run, with no browser.
  """

  use ExUnit.Case, async: true

  alias Conductor.Core.Facts.DeployFailed
  alias Conductor.Core.Facts.SensorRead
  alias Conductor.Core.ToDo
  alias ConductorWeb.ProgressPages
  alias ConductorWeb.ProgressRows

  @now ~U[2026-12-07 21:12:00Z]

  test "each data state of the design draws its lanes, its burn-down, its measures and its error notice" do
    for %{state: state, read: read, error: error} <- ProgressPages.states() do
      page = draw(ProgressRows.of(read), error)

      assert count(page, ~s([id^="lane-"][id$="-state"])) == length(read.lanes), state
      assert count(page, "#progress-error") == if(error, do: 1, else: 0), state
      # The burn-down draws its line from the second day on.
      assert count(page, "#burn-down svg") == if(length(read.days) > 1, do: 1, else: 0), state
      assert count(page, ~s([id^="measure-"][id$="-goal"])) == 9, state
    end
  end

  test "a lane shows the color of its state and its time in that state" do
    rows =
      ProgressRows.of(%{
        read()
        | lanes: [
            lane(1, nil, 7800),
            lane(2, "ci-running", 60, delayed?: true),
            lane(3, "guard-refused", 60),
            lane(4, "session-not-ended", 60),
            lane(5, "ci-running", nil)
          ]
      })

    assert Enum.map(rows.lanes, &{&1.card, &1.state, &1.time}) == [
             {"1", :success, "2 h 10 min"},
             {"2", :error, "1 min"},
             {"3", :error, "1 min"},
             {"4", :idle, "1 min"},
             {"5", :warning, "–"}
           ]
  end

  test "a to-do item of no Card names its failed Deploy or its unreachable Sensor" do
    deploy = %{
      card: nil,
      cause: "deploy-failed",
      waits_on: "the Deploy",
      commit: "9b0e7d4c1a",
      step: "smoke test",
      error: "exit 1",
      log_tail: ""
    }

    sensor = %{
      card: nil,
      cause: "sensor-unreachable",
      waits_on: "the GitHost",
      sensor: :git_host,
      result: :timeout,
      failures: 3
    }

    rows = ProgressRows.of(%{read() | owner: [deploy], tech_lead: [sensor]})

    assert [
             %{
               dom_id: "owner-to-do-deploy-failed",
               reason: "Deploy of 9b0e7d4 failed at smoke test",
               state: :error
             }
           ] = rows.owner

    assert [
             %{
               dom_id: "tech-lead-to-do-sensor-unreachable",
               reason: "3 reads in a row failed",
               state: :warning
             }
           ] = rows.tech_lead
  end

  # Each item of no Card that `Conductor.Core.ToDo` gives, built by its own functions (conductor#358).
  test "each to-do item of no Card that ToDo gives, also one the TechLead did not see, gets a reason" do
    [deploy] =
      ToDo.deploy(
        %DeployFailed{commit: "9b0e7d4c1a", step: "build", error: "exit 1", log_tail: ""},
        :tech_lead
      )

    reads = ToDo.put_read(%{}, %SensorRead{sensor: :board, result: :timeout})
    reads = ToDo.put_read(reads, %SensorRead{sensor: :board, result: :error})
    [sensor] = ToDo.sensors(reads, :owner)

    items = [
      deploy,
      sensor,
      ToDo.not_acknowledged(deploy, @now),
      ToDo.not_acknowledged(sensor, @now)
    ]

    rows = ProgressRows.of(%{read() | owner: items, tech_lead: items})

    for list <- [rows.owner, rows.tech_lead] do
      assert Enum.map(list, & &1.reason) == [
               "Deploy of 9b0e7d4 failed at build",
               "2 reads in a row failed",
               "The TechLead did not see this: a failed Deploy of Conductor",
               "The TechLead did not see this: " <> sensor.waits_on
             ]
    end

    assert %{dom_id: "owner-to-do-not-acknowledged", title: "not seen by the TechLead"} =
             Enum.at(rows.owner, 2)
  end

  # The lanes give the time of the last Clock Fact; a to-do list read before it shows no time.
  test "a to-do item read with no time of a Clock Fact shows no time" do
    item = %{
      card: "conductor#7",
      stop: 1,
      cause: "ci-failed",
      waits_on: "CI failed",
      text: nil,
      since: @now,
      delayed_at: nil,
      time_left: 600
    }

    assert %{tech_lead: [%{time: "", reason: "CI failed, 10 min left of its budget"}]} =
             ProgressRows.of(%{read() | now: nil, tech_lead: [item]})
  end

  test "the burn-down states the change of the open Cards over its days" do
    days = fn opens ->
      for {open, i} <- Enum.with_index(opens),
          do: %{day: Date.add(~D[2026-12-01], i), total: 10, closed: 10 - open, open: open}
    end

    assert ProgressRows.of(%{read() | days: days.([5])}).burn_down.change == "first count today"

    assert ProgressRows.of(%{read() | days: days.([5, 3])}).burn_down.change ==
             "−2 open in 2 days"

    assert ProgressRows.of(%{read() | days: days.([3, 5])}).burn_down.change ==
             "+2 open in 2 days"

    assert ProgressRows.of(%{read() | days: days.([4, 4])}).burn_down.change ==
             "±0 open in 2 days"
  end

  test "a measure with no value in the newest week shows it is not measured, and a time of hours shows hours" do
    weeks = [
      %{period: "2026-W48", measures: [measure("lead_time", %{"median" => 2 * 86_400})]},
      %{
        period: "2026-W49",
        measures: [
          measure("lead_time", "not measured"),
          %{measure("owner_moves", "not measured") | target: 0},
          measure("time_to_restore", %{"median" => 9000, "longest" => 9000})
        ]
      }
    ]

    measures = Map.new(ProgressRows.of(%{read() | weeks: weeks}).measures, &{&1.dom_id, &1})

    assert %{value: nil, measured: false, values: [172_800]} = measures["measure-lead_time"]
    assert %{state: :idle, measured: false} = measures["measure-owner_moves"]
    assert %{value: "2.5 h", measured: true} = measures["measure-time_to_restore"]

    assert %{detail: "not counted in 2026-W49", group: "Speed"} =
             measures["measure-deploy_frequency"]
  end

  # What the Queries read with nothing in it, at the time of the last Clock Fact.
  defp read,
    do: %{
      now: @now,
      lanes: [],
      owner: [],
      tech_lead: [],
      roadmap: %{milestone: nil, titles: %{}, ready: [], one: [], more: []},
      days: [],
      weeks: []
    }

  defp lane(n, cause, seconds, opts \\ []),
    do: %{
      card: "conductor##{n}",
      title: nil,
      cause: cause,
      words: if(cause, do: "waiting", else: "working"),
      delayed?: Keyword.get(opts, :delayed?, false),
      since: seconds && DateTime.add(@now, -seconds),
      seconds: seconds,
      line: nil
    }

  defp measure(name, value), do: %{name: name, goal: "Speed", target: nil, value: value}

  # The page as the LiveView draws it.
  defp draw(data, error),
    do:
      %{flash: %{}, data: data, error: error, menu_open: false, __changed__: nil}
      |> ConductorWeb.ProgressLive.render()
      |> Phoenix.LiveViewTest.rendered_to_string()
      |> LazyHTML.from_fragment()

  defp count(page, selector), do: page |> LazyHTML.query(selector) |> Enum.count()
end
