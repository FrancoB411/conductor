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

      assert count(page, "#lanes-stack > article") == length(read.lanes), state
      # The tray of the Card on top, once the Dependencies Fact gives the milestone.
      assert count(page, "[data-tray]") == if(read.lanes == [], do: 0, else: 1), state
      assert count(page, "#progress-error") == if(error, do: 1, else: 0), state
      # The burn-down draws its line from the second day on.
      assert count(page, "#burn-down svg") == if(length(read.days) > 1, do: 1, else: 0), state
      assert count(page, ~s([id^="measure-"][id$="-goal"])) == 9, state
    end
  end

  test "a Lane card shows its pill, its total time, its ETA and its timing, as the approved design writes them" do
    rows =
      ProgressRows.of(%{
        read()
        | lanes: [
            lane(1, nil, 7800),
            lane(2, "ci-running", 60, delayed?: true, eta: "4:27 PM"),
            lane(3, "ci-running", nil)
          ]
      })

    assert Enum.map(rows.lanes, &{&1.number, &1.pill, &1.time, &1.since, &1.eta, &1.timing}) == [
             {"#1", {"Working", :moving}, "2h 10m", "2h 10m", nil, :on_time},
             {"#2", {"CI", :machine}, "1m", "1m", "4:27 PM", :delayed},
             {"#3", {"CI", :machine}, "–", "–", nil, :on_time}
           ]

    # With no line of its Action log, the now line says its state.
    assert Enum.map(rows.lanes, & &1.now) == ["Working", "Waiting", "Waiting"]
    assert [%{id: "conductor-1", pr: nil}, %{pr: "PR 2"}, _three] = rows.lanes
  end

  test "the tray of the Card on top draws its neighbours, its milestone and the Draft chips of the milestone" do
    lanes = [lane(431, nil, 60), lane(9, nil, 60, repo: "platform")]

    milestone = %{title: "Release 2", url: "https://git.example.org/m/9", open: 4, closed: 3}
    own = {"conductor", "Release 2"}
    titles = Map.new([430, 431, 432, 433], &{"conductor##{&1}", "Card #{&1}"})

    roadmap = %{
      milestone: milestone,
      titles: titles,
      cards:
        %{
          "conductor#430" => %{waits_on: [], waited_by: ["conductor#431", "conductor#432"]},
          "conductor#431" => %{waits_on: ["conductor#430"], waited_by: ["conductor#433"]},
          "conductor#432" => %{waits_on: ["conductor#430"], waited_by: []},
          "conductor#433" => %{waits_on: ["conductor#431"], waited_by: []}
        }
        |> Map.new(fn {card, links} -> {card, Map.put(links, :milestone, own)} end),
      milestones: %{own => milestone},
      names: titles,
      draft: {"Draft", :not_running},
      ready: [],
      one: [],
      more: []
    }

    data = ProgressRows.of(%{read() | lanes: lanes, roadmap: roadmap})
    tray = ProgressRows.tray(data, "conductor#431")

    assert tray.milestone == %{
             name: "Release 2",
             href: "https://git.example.org/m/9",
             closed: 3,
             total: 7,
             running: 1
           }

    assert tray.picked.number == "#431"
    assert tray.edges == [{"conductor#430", "conductor#431"}, {"conductor#431", "conductor#433"}]
    assert tray.cards["conductor#430"].why == "Ready: nothing in its way"
    assert tray.cards["conductor#433"].why == "Waits on #431"
    assert Enum.map(tray.drafts.ready, & &1.number) == ["#430"]
    assert Enum.map(tray.drafts.waiting, & &1.number) == ["#432", "#433"]

    # A Card of another repo keeps its repo. The Sensor read no link and no milestone of it: no edge, and no milestone
    # bar (conductor#465).
    other = ProgressRows.tray(data, "platform#9")
    assert other.picked.number == "platform#9"
    assert other.edges == []
    assert other.milestone == nil

    assert ProgressRows.tray(data, nil) == nil
    # A Card whose Engineer stopped running has no Lane, so no tray.
    assert ProgressRows.tray(data, "conductor#999") == nil

    assert ProgressRows.tray(%{data | roadmap: %{roadmap | milestone: nil}}, "conductor#431") ==
             nil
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
      roadmap: %{
        milestone: nil,
        titles: %{},
        ready: [],
        one: [],
        more: [],
        cards: %{},
        draft: {"Draft", :not_running}
      },
      days: [],
      weeks: []
    }

  defp lane(n, cause, seconds, opts \\ []),
    do: %{
      card: "#{Keyword.get(opts, :repo, "conductor")}##{n}",
      title: nil,
      cause: cause,
      words: if(cause, do: "waiting", else: "working"),
      delayed?: Keyword.get(opts, :delayed?, false),
      since: seconds && DateTime.add(@now, -seconds),
      seconds: seconds,
      line: nil,
      pill: if(cause, do: {"CI", :machine}, else: {"Working", :moving}),
      total: seconds,
      eta: Keyword.get(opts, :eta),
      summary: nil,
      pr: if(cause, do: n)
    }

  defp measure(name, value), do: %{name: name, goal: "Speed", target: nil, value: value}

  # The page as the LiveView draws it.
  defp draw(data, error),
    do:
      %{
        flash: %{},
        data: data,
        error: error,
        top: data.lanes |> Enum.map(& &1.card) |> List.first(),
        menu_open: false,
        __changed__: nil
      }
      |> ConductorWeb.ProgressLive.render()
      |> Phoenix.LiveViewTest.rendered_to_string()
      |> LazyHTML.from_fragment()

  defp count(page, selector), do: page |> LazyHTML.query(selector) |> Enum.count()
end
