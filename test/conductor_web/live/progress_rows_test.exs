defmodule ConductorWeb.ProgressRowsTest do
  @moduledoc """
  The Progress page (conductor#182) puts what its Queries read into the words and colors of its parts
  (`ConductorWeb.ProgressRows`, `ConductorWeb.ProgressMeasures`), and draws each data state of its approved design.
  The visual test (`test/visual/progress.spec.mjs`) compares the pictures of the same states in a browser, under the
  e2e tag only; this test draws them in every run, with no browser.
  """

  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Conductor.Core.Facts.DeployFailed
  alias Conductor.Core.Facts.SensorRead
  alias Conductor.Core.ToDo
  alias ConductorWeb.LaneComponents
  alias ConductorWeb.MilestoneDrawings
  alias ConductorWeb.ProgressPages
  alias ConductorWeb.ProgressRows

  @now ~U[2026-12-07 21:12:00Z]

  # The panels of the approved design, in their order on the page.
  @panels ~w(owner-to-do tech-lead-to-do lanes milestones shipped performance)

  test "each data state of the design draws its lanes, its measures and its error notice, and only the panels of the design" do
    for %{state: state, read: read, error: error} <- ProgressPages.states() do
      page = draw(ProgressRows.of(read), error)

      assert count(page, "#lanes-stack > article") == length(read.lanes), state
      # The tray of the Card on top, once the Dependencies Fact gives the milestone.
      assert count(page, "[data-tray]") == if(read.lanes == [], do: 0, else: 1), state
      assert count(page, "#progress-error") == if(error, do: 1, else: 0), state
      assert page |> LazyHTML.query("section[id]") |> LazyHTML.attribute("id") == @panels, state

      # Six measures in the section Speed, and four in Reliability (conductor#582, conductor#611, conductor#671,
      # conductor#596).
      assert count(page, "#performance-speed [data-measure]") == 6, state
      assert count(page, "#performance-reliability [data-measure]") == 4, state
    end
  end

  test "a Lane card shows its pill, its total time, its ETA and its timing, and nothing more, as the approved design writes them" do
    rows =
      ProgressRows.of(%{
        read()
        | lanes: [
            lane(1, nil, 7800),
            lane(2, "ci-running", 60, delayed?: true, eta: "4:27 PM"),
            lane(3, "ci-running", nil)
          ]
      })

    assert Enum.map(rows.lanes, &{&1.number, &1.pill, &1.time, &1.eta, &1.timing}) == [
             {"#1", {"Working", :moving}, "2h 10m", nil, :on_time},
             {"#2", {"CI", :machine}, "1m", "4:27 PM", :delayed},
             {"#3", {"CI", :machine}, "–", nil, :on_time}
           ]

    # The Engineer Card shows only its Card: no now line and no description (conductor#485).
    for lane <- rows.lanes,
        do: refute(Map.has_key?(lane, :now) or Map.has_key?(lane, :description))

    assert [%{id: "conductor-1", pr: nil}, %{pr: "PR 2"}, _three] = rows.lanes
  end

  # Three open milestones, the oldest first; a Card of the second waits on a Card of the third, and a closed milestone
  # holds a Card that the first waits on.
  @three [
    {1, "First", %{"conductor#10" => ["conductor#50"], "conductor#11" => []}},
    {2, "Second", %{"conductor#20" => [], "conductor#21" => ["conductor#31"]}},
    {3, "Third", %{"conductor#30" => [], "conductor#31" => ["conductor#30"]}}
  ]

  test "the tray of the Card on top links to the drawer of its milestone, and a Card of no open milestone says so" do
    lanes = [lane(31, nil, 60), lane(9, nil, 60, repo: "platform")]
    data = ProgressRows.of(%{read() | lanes: lanes, roadmap: roadmap(@three)})

    assert ProgressRows.tray(data, "conductor#31") == %{
             card: "conductor-31",
             milestone: %{place: 2, name: "Third", drawer: "milestone-2"}
           }

    # A Card of another repo in no open milestone: the tray says so.
    assert ProgressRows.tray(data, "platform#9") == %{card: "platform-9", milestone: nil}
    assert ProgressRows.tray(data, nil) == nil
    # A Card whose Engineer stopped running has no Lane, so no tray.
    assert ProgressRows.tray(data, "conductor#999") == nil
  end

  # conductor#603, conductor#697: a read draws no graph; the page draws one graph at a time in the background.
  test "a read draws no graph, and a graph that stays the same keeps its drawings from one read to the next" do
    data = ProgressRows.of(%{read() | roadmap: roadmap(@three)})
    none = MilestoneDrawings.new()
    rows = MilestoneDrawings.put(data, none).milestones
    assert Enum.map(rows, & &1.layouts) == [:pending, :pending, :pending]

    # A task draws one graph, and no other graph starts before it ends.
    {graph, key, drawing} = MilestoneDrawings.next(none, data)
    assert MilestoneDrawings.next(drawing, data) == nil
    [at] = for {row, at} <- Enum.with_index(data.milestones), row.graph == graph, do: at

    drawn =
      MilestoneDrawings.drawn(drawing, key, {:ok, LaneComponents.graph_layouts(graph)})

    layouts = Enum.map(MilestoneDrawings.put(data, drawn).milestones, & &1.layouts)
    assert [_, _, _, _] = Enum.at(layouts, at)
    assert List.delete_at(layouts, at) == [:pending, :pending]

    # The next graph is another one.
    assert {other, _key, _drawing} = MilestoneDrawings.next(drawn, data)
    assert other != graph

    # A graph that changed waits for its own drawing, and a new load keeps only the drawings of its graphs.
    changed =
      ProgressRows.of(%{read() | roadmap: roadmap([{1, "First", %{"conductor#10" => []}}])})

    assert [%{layouts: :pending}] = MilestoneDrawings.put(changed, drawn).milestones
    assert MilestoneDrawings.keep(drawn, changed).drawn == %{}
  end

  test "a drawer that the Owner opened comes first, then the milestones of the Cards in play, then the others" do
    data = ProgressRows.of(%{read() | roadmap: roadmap(@three)})
    [first, second, third] = data.milestones
    rows = [%{first | running: 0}, %{second | running: 0}, %{third | running: 1}]
    data = %{data | milestones: rows}

    assert order(MilestoneDrawings.new(), data) == [third.graph, first.graph, second.graph]

    opened = MilestoneDrawings.open(MilestoneDrawings.new(), second.id)
    assert order(opened, data) == [second.graph, third.graph, first.graph]
    assert MilestoneDrawings.close(opened, second.id) == MilestoneDrawings.new()
  end

  test "a crashed drawing leaves its graph pending, and the page draws it again only after the next load" do
    data = ProgressRows.of(%{read() | roadmap: roadmap([{1, "First", %{"conductor#10" => []}}])})
    {graph, key, drawing} = MilestoneDrawings.next(MilestoneDrawings.new(), data)

    crashed = MilestoneDrawings.drawn(drawing, key, {:exit, :crash})
    assert crashed.drawn == %{}
    assert MilestoneDrawings.next(crashed, data) == nil

    assert {^graph, ^key, _drawing} =
             crashed |> MilestoneDrawings.keep(data) |> MilestoneDrawings.next(data)
  end

  # The graphs of `data` in the order in which the page draws them.
  defp order(drawings, data) do
    case MilestoneDrawings.next(drawings, data) do
      nil ->
        []

      {graph, key, drawing} ->
        [graph | order(MilestoneDrawings.drawn(drawing, key, {:ok, []}), data)]
    end
  end

  # Rule: the milestones stand in dependency order across milestones (conductor#485).
  test "a milestone stands before each milestone whose Cards wait on its Cards, and ties go by the oldest first" do
    rows = ProgressRows.of(%{read() | roadmap: roadmap(@three)}).milestones

    assert Enum.map(rows, &{&1.place, &1.name, &1.id}) == [
             {1, "First", "milestone-1"},
             {2, "Third", "milestone-2"},
             {3, "Second", "milestone-3"}
           ]

    # A Card that waits on a Card of an open milestone that the Sensor read only as a blocker outside its own.
    outside = %{"conductor#99" => %{title: "Card 99", milestone: "Second"}}

    rows =
      ProgressRows.of(%{
        read()
        | roadmap:
            roadmap(
              [{1, "First", %{"conductor#10" => ["conductor#99"]}}, {2, "Second", %{}}],
              outside
            )
      }).milestones

    assert Enum.map(rows, & &1.name) == ["Second", "First"]

    # A cycle across milestones: the oldest stands first.
    cycle = [
      {5, "Later", %{"conductor#1" => ["conductor#2"]}},
      {4, "Sooner", %{"conductor#2" => ["conductor#1"]}}
    ]

    assert ProgressRows.of(%{read() | roadmap: roadmap(cycle)}).milestones |> Enum.map(& &1.name) ==
             ["Sooner", "Later"]

    # A closed milestone gets no row.
    closed = roadmap([{1, "Open", %{}}, {2, "Closed", %{}}])
    closed = put_in(closed, [:milestones, "Closed", :state], "closed")

    assert ProgressRows.of(%{read() | roadmap: closed}).milestones |> Enum.map(& &1.name) == [
             "Open"
           ]
  end

  # conductor#715: a milestone with no Card yet is new, not finished.
  test "an open milestone with no Card does not say that all its Cards are done" do
    held = [%{repo: "guides", url: "https://git.example.org/dendral/guides/milestone/21"}]

    roadmap =
      roadmap([{1, "Finished", %{"conductor#1" => []}}, {2, "New", %{}}])
      |> update_in([:milestones, "Finished"], &%{&1 | open: 0, closed: 1})
      |> update_in([:milestones], fn milestones ->
        Map.new(milestones, fn {title, m} -> {title, Map.put(m, :open_in, held)} end)
      end)

    data = ProgressRows.of(%{read() | roadmap: roadmap})

    assert Enum.map(data.milestones, &{&1.name, &1.still_open}) == [
             {"Finished", held},
             {"New", []}
           ]

    page = draw(data, false)
    assert count(page, "#milestone-1 [data-still-open]") == 1
    assert count(page, "#milestone-2 [data-still-open]") == 0
  end

  # Rule: the Shipped panel lists closed milestones newest close first, and the Milestones panel lists open ones only
  # (conductor#499).
  test "the Shipped panel lists the closed milestones newest close first, each with its close date, and the Milestones panel holds none of them" do
    roadmap =
      roadmap([
        {1, "Open", %{"conductor#1" => []}},
        {2, "Shipped first", %{"conductor#2" => []}},
        {3, "Shipped last", %{"conductor#3" => [], "conductor#4" => ["conductor#3"]}}
      ])
      |> close("Shipped first", ~U[2026-12-10 15:00:00Z], ~D[2026-12-10])
      # 00:25 UTC on 2026-12-17 is still 2026-12-16 on the Owner's wall.
      |> close("Shipped last", ~U[2026-12-17 00:25:00Z], ~D[2026-12-16])

    data = ProgressRows.of(%{read() | roadmap: roadmap})

    assert Enum.map(data.milestones, & &1.name) == ["Open"]

    assert Enum.map(data.shipped, &{&1.id, &1.name, &1.place, &1.closed_on}) == [
             {"shipped-1", "Shipped last", nil, "Dec 16, 2026"},
             {"shipped-2", "Shipped first", nil, "Dec 10, 2026"}
           ]

    # Each shipped drawer holds the graph of its milestone, and gets its drawings when the Owner opens it.
    [last, _first] = data.shipped
    assert Enum.sort(last.graph.order) == ["conductor#3", "conductor#4"]
    shown = MilestoneDrawings.open(MilestoneDrawings.new(), last.id)
    {graph, key, drawing} = MilestoneDrawings.next(shown, data)
    assert graph == last.graph
    drawn = MilestoneDrawings.drawn(drawing, key, {:ok, LaneComponents.graph_layouts(graph)})
    assert [%{layouts: [_, _, _, _]}, _first] = MilestoneDrawings.put(data, drawn).shipped

    # The page draws the Shipped panel below the Milestones panel, one drawer for each closed milestone.
    page = draw(data, false)
    assert count(page, "#shipped details") == 2
    assert count(page, "#milestones details") == 1

    assert page |> LazyHTML.query("#shipped-1 [data-closed-on]") |> LazyHTML.text() =~
             "Dec 16, 2026"

    assert count(page, "#shipped [data-place]") == 0
  end

  property "for any milestones whose Cards wait on Cards of other milestones with no cycle, each stands after the milestones it waits on" do
    check all(
            count <- integer(1..7),
            ages <- uniq_list_of(integer(1..100), length: count),
            links <- list_of({integer(0..(count - 1)), integer(0..(count - 1))}, max_length: 12)
          ) do
      # A link {a, b} with a < b: a Card of milestone b waits on a Card of milestone a, so no cycle forms.
      links = for {a, b} <- links, a != b, do: {min(a, b), max(a, b)}

      milestones =
        for {age, i} <- Enum.with_index(ages) do
          waits = for {a, ^i} <- links, do: "conductor##{a * 10}"
          {age, "M#{i}", %{"conductor##{i * 10}" => [], "conductor##{i * 10 + 1}" => waits}}
        end

      places =
        ProgressRows.of(%{read() | roadmap: roadmap(milestones)}).milestones
        |> Map.new(&{&1.name, &1.place})

      assert map_size(places) == count
      for {a, b} <- links, do: assert(places["M#{a}"] < places["M#{b}"])
    end
  end

  # The roadmap of the open milestones `milestones`, each `{id, title, cards}` with each open Card and the Cards it
  # waits on, as the StateKeeper gives it (`members` as `graphs`).
  defp roadmap(milestones, outside \\ %{}) do
    graphs =
      Map.new(milestones, fn {_id, title, cards} ->
        {title,
         Map.new(cards, fn {card, on} ->
           {card, %{title: "Card #{card}", open: true, blockers: on}}
         end)}
      end)

    %{
      read().roadmap
      | cards: %{}
    }
    |> Map.merge(%{
      done: {"Done", :not_running},
      graphs: graphs,
      other_blockers: outside,
      milestones:
        Map.new(milestones, fn {id, title, cards} ->
          {title,
           %{id: id, title: title, state: "open", url: "#", open: map_size(cards), closed: 0}}
        end)
    })
  end

  # The roadmap with the milestone `title` closed at `at`, on the Owner's date `on`, each of its Cards closed
  # (conductor#499).
  defp close(roadmap, title, at, on),
    do:
      roadmap
      |> update_in([:milestones, title], &%{&1 | state: "closed", closed: &1.open, open: 0})
      |> update_in([:milestones, title], &Map.merge(&1, %{closed_at: at, closed_on: on}))
      |> update_in([:graphs, title], fn held ->
        Map.new(held, fn {card, entry} -> {card, %{entry | open: false}} end)
      end)

  # conductor#669: a list can hold many capacity signals, so each row has an id of its own.
  test "a capacity signal shows its line, and each row names its signal in its id" do
    items =
      for signal <- ["server memory", "server disk /"],
          do: %{card: nil, cause: "capacity", waits_on: "#{signal} at 70% of 85%", signal: signal}

    rows = ProgressRows.of(%{read() | owner: items, tech_lead: items})

    assert [
             %{
               dom_id: "owner-to-do-capacity-server-memory",
               title: "server memory at 70% of 85%"
             },
             %{dom_id: "owner-to-do-capacity-server-disk-"}
           ] = rows.owner

    assert [%{dom_id: "tech-lead-to-do-capacity-server-memory", state: :warning}, _disk] =
             rows.tech_lead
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

  # conductor#581: the measures, from the hours of the one Query of the window.
  test "a measure with no value at the newest hour is not measured, and its chart has no value at that hour" do
    today = %{
      period: "last-24-hours",
      hours: [
        %{
          at: ~U[2026-12-07 14:00:00Z],
          hour: 9,
          measures: [measure("build_to_merge", 7200, 9000)]
        },
        %{
          at: ~U[2026-12-07 15:00:00Z],
          hour: 10,
          measures: [
            measure("build_to_merge", :not_measured, 9000),
            measure("cards_merged", 2.0, 2),
            measure("ci_rounds", 5.1, 3),
            measure("ci_round_minutes", 8.5, 7),
            measure("change_failure_rate", 0.1, 0.15),
            measure("delays", 0, 0)
          ]
        }
      ]
    }

    measures = measures_of(today)

    assert %{
             value: nil,
             measured: false,
             values: [7200, nil],
             states: [:success, :idle],
             state: :idle
           } =
             measures["measure-build_to_merge"]

    # "2 or more" meets 2. "3" misses 5.1, far off goal. "under 7 min" misses 8.5 min. "under 15%" meets 10%.
    # "0" meets 0. Each measure shows the value, its unit, and a note of now and the goal (conductor#582).
    assert %{
             value: "2",
             unit: "/h",
             state: :success,
             detail: "2 this hour · 2 in 24 h · goal 2+/h"
           } =
             measures["measure-cards_merged"]

    assert %{
             value: "8.5",
             unit: "min",
             state: :warning,
             detail: "8.5 min p90 now · goal under 7 min"
           } =
             measures["measure-ci_round_minutes"]

    assert %{value: "5.1", unit: "", state: :error, detail: "5.1 per Card now · goal 3"} =
             measures["measure-ci_rounds"]

    assert %{
             value: "10",
             unit: "%",
             state: :success,
             detail: "10% of merges in 24 h · goal under 15%"
           } =
             measures["measure-change_failure_rate"]

    assert %{value: "0", state: :success, detail: "0 this hour · 0 in 24 h · goal 0"} =
             measures["measure-delays"]

    # A measure that the hour does not hold: no value, and its group from its name.
    assert %{measured: false, detail: "no value in 24 h", group: "Reliability"} =
             measures["measure-owner_messages_per_card"]

    # Before the Measures Sensor read the window since the start: no hour, and the measure loads (conductor#685).
    assert %{detail: "", loading: true} =
             Map.new(ProgressRows.of(read()).measures, &{&1.id, &1})["measure-build_to_merge"]
  end

  # conductor#611: the p90 of the page loads of the hour shows in seconds, in the Speed group, with the goal and a note
  # that Conductor keeps today only.
  test "a page load p90 of 1.48 s shows 1.5 s, on its goal of under 2 s, and 5.5 s is far off goal" do
    hour = fn value ->
      %{at: ~U[2026-12-07 14:00:00Z], hour: 9, measures: [measure("page_load", value, 2)]}
    end

    assert %{
             label: "Page load (p90)",
             group: "Speed",
             value: "1.5",
             unit: "s",
             state: :success,
             detail: "1.5 s p90 this hour · goal under 2 s · today"
           } = measures_of(%{period: "last-24-hours", hours: [hour.(1.48)]})["measure-page_load"]

    assert %{state: :warning} =
             measures_of(%{period: "last-24-hours", hours: [hour.(2.5)]})["measure-page_load"]

    assert %{state: :error} =
             measures_of(%{period: "last-24-hours", hours: [hour.(5.5)]})["measure-page_load"]
  end

  # conductor#596: the goal of the Owner is under 2, and more than 4 is far off goal.
  test "the rule breaks per 100 sentences show their goal, and turn red past 4" do
    shown = fn value ->
      hour = %{
        at: ~U[2026-12-07 14:00:00Z],
        hour: 9,
        measures: [measure("rule_breaks_per_100", value, 2)]
      }

      measures_of(%{period: "last-24-hours", hours: [hour]})["measure-rule_breaks_per_100"]
    end

    assert %{
             label: "Rule breaks per 100 sentences",
             group: "Reliability",
             value: "1.5",
             unit: "",
             state: :success,
             detail: "1.5 per 100 sentences in 24 h · goal under 2"
           } = shown.(1.5)

    assert %{state: :warning} = shown.(2.0)
    assert %{state: :warning} = shown.(4.0)
    assert %{state: :error, value: "8.5"} = shown.(8.5)
  end

  # conductor#582: a time of a day or more shows in days, and a time far over its goal is red.
  test "a time from Build to merge of two days shows 2 d, far off goal" do
    today = %{
      period: "last-24-hours",
      hours: [
        %{
          at: ~U[2026-12-07 14:00:00Z],
          hour: 9,
          measures: [measure("build_to_merge", 7200, 9000)]
        },
        %{
          at: ~U[2026-12-07 15:00:00Z],
          hour: 10,
          measures: [measure("build_to_merge", 2 * 86_400, 9000)]
        }
      ]
    }

    measures = measures_of(today)

    assert %{value: "2", unit: "d", states: [:success, :error], state: :error} =
             measures["measure-build_to_merge"]
  end

  # What the Queries read with nothing in it, at the time of the last Clock Fact.
  defp read,
    do: %{
      now: @now,
      lanes: [],
      owner: [],
      tech_lead: [],
      roadmap: %{
        read?: true,
        titles: %{},
        ready: [],
        one: [],
        more: [],
        cards: %{},
        draft: {"Draft", :not_running}
      },
      today: %{period: nil, hours: []},
      days: [],
      capacity: nil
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

  # The measures of the page for `today`, by their element ids.
  defp measures_of(today),
    do: Map.new(ProgressRows.of(%{read() | today: today}).measures, &{&1.id, &1})

  defp measure(name, value, target),
    do: %{name: name, goal: "Speed", target: target, value: value}

  # The page as the LiveView draws it.
  defp draw(data, error),
    do:
      %{
        flash: %{},
        data: data,
        error: error,
        top: data.lanes |> Enum.map(& &1.card) |> List.first(),
        loaded: true,
        menu_open: false,
        __changed__: nil
      }
      |> ConductorWeb.ProgressLive.render()
      |> Phoenix.LiveViewTest.rendered_to_string()
      |> LazyHTML.from_fragment()

  defp count(page, selector), do: page |> LazyHTML.query(selector) |> Enum.count()

  test "each unsigned comment has a row of its own, also when the TechLead did not see it (conductor#760)" do
    items = ToDo.unsigned(%{"conductor#1" => [7, 8]}, :tech_lead)
    late = Enum.map(items, &ToDo.not_acknowledged(&1, ~U[2026-12-25 12:00:00Z]))
    rows = ProgressRows.of(%{read() | owner: late, tech_lead: items})

    assert Enum.map(rows.tech_lead, & &1.dom_id) == [
             "tech-lead-to-do-unsigned-comment-conductor-1-7",
             "tech-lead-to-do-unsigned-comment-conductor-1-8"
           ]

    assert [%{reason: "Find who wrote or changed conductor#1/7, then delete it"} | _rest] =
             rows.tech_lead

    assert [%{dom_id: "owner-to-do-not-acknowledged-conductor-1-7", reason: reason} | _rest] =
             rows.owner

    assert reason =~ "The TechLead did not see this: the comment 7 on conductor#1"
  end
end
