defmodule ConductorWeb.ProgressLiveTest do
  @moduledoc """
  The Progress page (conductor#182; `ConductorWeb.ProgressLive`) reads again at each Event of the EventBus: when a
  Card's Stop changes, the open page shows the new state with no reload. A read that fails keeps the state it read last
  on the page and shows the error notice, and the next read that works clears it. A renamed `actions` table stands in
  for a StateKeeper that cannot read the Performance measures. The page shows the ten measures of the last 24 hours
  (conductor#619). The StateKeeper computes them at each read (conductor#581). The page shows them in the sections Speed
  and Reliability (conductor#582).

  It keeps the rule "A Display loads its snapshot in the background, one load at a time" (conductor#603;
  guides/architecture/ui-and-operations.md, section 2): a burst of Events during a load starts one more load, and no
  Event clause of a page under `lib/conductor_web/live/` reads in the page's process.
  """

  # Not async: the StateKeeper, the test GitHost and the test Engineer are named processes.
  use ExUnit.Case, async: false
  use Mimic

  import Conductor.BoardActions, only: [drag_into_build: 1, reconcile: 0]
  import ExUnit.CaptureLog, only: [capture_log: 1]
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest
  import ConductorWeb.DisplayLoads

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.BoardActions
  alias Conductor.Core.Events.LimitChanged
  alias Conductor.Core.Events.StopChanged
  alias Conductor.Core.Facts.MeasureInputs
  alias Conductor.Inputs.API.Authenticator
  alias Conductor.Inputs.HookPass
  alias Conductor.Inputs.StopsPass
  alias Conductor.MilestoneWorld
  alias Conductor.Runtime.EventBus
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.Storage.Repo
  alias ConductorWeb.LaneComponents
  alias ConductorWeb.Progress

  @endpoint ConductorWeb.Endpoint

  # Mon 2026-12-07, 10:00 AM EST.
  @t0 ~U[2026-12-07 15:00:00Z]

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    BoardActions.start_board()
  end

  # The Stop on CI shows after 2 minutes and ends when CI ends (conductor#747). The StateKeeper publishes each
  # StopChanged Event on the EventBus, and the page that the Owner opened once draws each new state: no second
  # `live/2`.
  test "the open page shows the new state of a lane when the Card's Stop changes, with no reload",
       %{card: card} do
    StopsPass.run(DateTime.add(@t0, -60))
    drag_into_build(card)
    Fake.open_pull_request(card, "commit-1")
    Fake.set_ci(card, "pending")
    # The Engineer ends its turn, and the next read of the Card comes after it (conductor#600).
    HookPass.send(card, "Stop", @t0, %{"last_assistant_message" => "Pushed. CI runs."})
    reconcile()
    StopsPass.run(DateTime.add(@t0, 60))
    lane = "#lanes-stack-" <> String.replace(card, "#", "-")

    :ok = EventBus.subscribe()
    {:ok, view, _html} = live(build_conn(), "/progress")
    _html = loaded(view)
    assert has_element?(view, lane <> "-pill", "CI")
    assert has_element?(view, lane <> "-time", "1m")

    StopsPass.run(DateTime.add(@t0, 3 * 60))
    assert_receive {:event, %StopChanged{card: ^card, change: :shown}}
    _html = loaded(view)
    assert has_element?(view, lane <> "-pill", "CI")
    assert has_element?(view, lane <> "-time", "3m")

    HookPass.send(card, "UserPromptSubmit", DateTime.add(@t0, 4 * 60), %{"prompt" => "Go on."})
    Fake.ci_failed(card)
    reconcile()
    StopsPass.run(DateTime.add(@t0, 5 * 60))
    assert_receive {:event, %StopChanged{card: ^card, change: :ended}}
    _html = loaded(view)
    assert has_element?(view, lane <> "-pill", "Working")
    assert has_element?(view, lane <> "-time", "5m")
  end

  test "a failed read keeps the last lanes and shows the error notice until a read works", %{
    card: card
  } do
    drag_into_build(card)
    HookPass.send(card, "UserPromptSubmit", @t0, %{"prompt" => "Go on."})
    StopsPass.run(DateTime.add(@t0, 60))
    lane = "#lanes-stack-" <> String.replace(card, "#", "-")

    {:ok, view, _html} = live(build_conn(), "/progress")
    _html = loaded(view)
    assert has_element?(view, lane)
    refute has_element?(view, "#progress-error")

    # A press for a Card whose Engineer no longer runs changes nothing: the card on top stays on top.
    render_hook(view, "pick", %{"card" => "conductor-999999"})
    assert has_element?(view, lane <> "[data-top]")

    # Today's Performance measures read the starts of the merged Cards from the Action log; the Engineer Card reads no
    # Action log (conductor#485).
    :ok =
      StateKeeper.update(
        today([%{card: card, merged_at: @t0, commit: nil, ci: "success", jobs: %{}}])
      )

    Repo.query!("ALTER TABLE actions RENAME TO actions_away")
    log = capture_log(fn -> read_again(view) end)

    assert log =~ "could not read the starts of the merged Cards"
    assert has_element?(view, "#progress-error")
    assert has_element?(view, lane)

    Repo.query!("ALTER TABLE actions_away RENAME TO actions")
    read_again(view)

    refute has_element?(view, "#progress-error")
  end

  # The rule of guides/architecture/ui-and-operations.md, section 2 (conductor#603): a Display loads its snapshot in
  # the background, one load at a time. A suspended StateKeeper holds the first load, so each Event of the burst comes
  # during it.
  test "a burst of 50 Events during a load starts one more load, and no other" do
    {:ok, view, _html} = live(build_conn(), "/progress")
    _html = loaded(view)

    count_calls({Progress, :load, 1})
    on_exit(fn -> resume(StateKeeper) end)
    :ok = :sys.suspend(StateKeeper)

    for _n <- 1..50,
        do:
          :ok =
            EventBus.publish(%LimitChanged{from: 3, to: 4, period: "2026-W49", text: "Raised."})

    # The page's process reads nothing itself, so it answers while the load waits.
    assert render(view) =~ "progress-motion"
    assert_receive {:trace, _pid, :call, {Progress, :load, _args}}, 1_000
    assert started({Progress, :load, 1}) == 0

    :ok = :sys.resume(StateKeeper)
    _html = loaded(view)
    assert started({Progress, :load, 1}) == 1
    refute has_element?(view, "#progress-error")
  end

  test "no Event of a page under lib/conductor_web/live/ loads or reads in the page's process" do
    clauses =
      for file <- Path.wildcard("lib/conductor_web/live/**/*.ex"),
          clause <- event_clauses(file),
          do: Map.put(clause, :file, file)

    assert Enum.any?(clauses, &(&1.file =~ "progress_live.ex"))

    for %{file: file, line: line} = clause <- clauses do
      assert clause.reads == [],
             "#{file}:#{line} reads in the page's process: #{inspect(clause.reads)}"

      assert clause.background?, "#{file}:#{line} does not load with load_in_background/2"
    end
  end

  # The StateKeeper holds the first read for 2.1 seconds: a timer of the test, as a slow read takes real time.
  test "a load of more than 2 seconds logs one warning line with the time of each read" do
    on_exit(fn -> resume(StateKeeper) end)
    :ok = :sys.suspend(StateKeeper)

    log =
      capture_log(fn ->
        {:ok, view, _html} = live(build_conn(), "/progress")
        Process.send_after(self(), :slow, 2_100)
        assert_receive :slow, 3_000
        :ok = :sys.resume(StateKeeper)
        _html = loaded(view)
      end)

    assert [line] = Regex.scan(~r/The Progress page took \d+ ms to load: .*\./, log)
    assert hd(line) =~ ~r/lanes \d{4} ms, roadmap \d+ ms, to_do \d+ ms, today \d+ ms/
  end

  # conductor#603: the page draws each graph in the background, after the load.
  test "a load draws no milestone graph" do
    MilestoneWorld.record(MilestoneWorld.full_size(@t0))
    reject(&LaneComponents.graph_layouts/1)

    assert {:ok, data} = Progress.load(Authenticator.page_scope())
    assert length(data.milestones) == 12 and length(data.shipped) == 30
    assert Enum.all?(data.milestones ++ data.shipped, &(not Map.has_key?(&1, :layouts)))
  end

  # conductor#697: the page draws a graph again only when the data of that graph changed.
  test "an update that changes no milestone draws no graph again, and a changed milestone draws its own graph only" do
    note_drawings()
    first = {1, "Franco runs", %{"conductor#9001" => {true, []}}}
    MilestoneWorld.record([first, {2, "Franco rests", %{"conductor#9011" => {true, []}}}])
    {:ok, view, _html} = live(build_conn(), "/progress")
    _html = loaded(view)
    assert drawn() == [["conductor#9001"], ["conductor#9011"]]

    update(view)
    assert drawn() == []
    refute has_element?(view, "#milestones [data-graph-pending]")

    more = %{"conductor#9011" => {true, []}, "conductor#9012" => {true, ["conductor#9011"]}}
    MilestoneWorld.record([first, {2, "Franco rests", more}])
    update(view)
    assert drawn() == [["conductor#9011", "conductor#9012"]]
    refute has_element?(view, "#milestones [data-graph-pending]")
  end

  # conductor#603: the page draws the graph of an open Shipped drawer again when it changes, and of a closed one never.
  test "after the Owner closes a Shipped drawer, a load of a changed graph draws no graph for it" do
    open = {1, "Franco runs", %{"conductor#9001" => {true, []}}}
    closed_at = DateTime.add(@t0, -86_400)
    MilestoneWorld.record([open, {2, "Shipped", %{"conductor#9011" => {false, []}}, closed_at}])
    {:ok, view, _html} = live(build_conn(), "/progress")
    _html = loaded(view)
    assert has_element?(view, "#shipped-1 [data-graph-pending]")

    render_hook(view, "draw_graph", %{"id" => "shipped-1"})
    _html = loaded(view)
    refute has_element?(view, "#shipped-1 [data-graph-pending]")

    render_hook(view, "close_graph", %{"id" => "shipped-1"})
    more = %{"conductor#9011" => {false, []}, "conductor#9012" => {false, ["conductor#9011"]}}
    MilestoneWorld.record([open, {2, "Shipped", more, closed_at}])
    update(view)
    assert has_element?(view, "#shipped-1 [data-graph-pending]")
  end

  # An Event makes the page load again.
  defp update(view) do
    :ok = EventBus.publish(%LimitChanged{from: 3, to: 4, period: "2026-W49", text: "Raised."})
    loaded(view)
  end

  # Each drawing of a graph tells the test its Cards.
  defp note_drawings do
    Mimic.set_mimic_global()
    test = self()

    stub(LaneComponents, :graph_layouts, fn graph ->
      send(test, {:drawn, Enum.sort(graph.order)})
      call_original(LaneComponents, :graph_layouts, [graph])
    end)
  end

  # The Cards of each graph that the page drew since the last call, in order.
  defp drawn do
    receive do
      {:drawn, cards} -> [cards | drawn()]
    after
      0 -> []
    end
  end

  defp resume(name) do
    if pid = Process.whereis(name), do: :sys.resume(pid)
  end

  # The Rule "The Progress page shows the ten measures of the last 24 hours in two sections" (conductor#581,
  # conductor#582, conductor#619).
  test "the page shows the ten measures of the last 24 hours in the sections Speed and Reliability, each with its value at the hour of the read and its chart" do
    # 10:05 AM: the hour of 10 AM has begun.
    StopsPass.run(DateTime.add(@t0, 5 * 60))

    # Two Cards merged at 9:10 AM and 9:20 AM, and one at 9:40 AM, with a red master after the last one.
    merges = [
      %{
        card: "conductor#1",
        merged_at: DateTime.add(@t0, -50 * 60),
        commit: nil,
        ci: "success",
        jobs: %{}
      },
      %{
        card: "conductor#2",
        merged_at: DateTime.add(@t0, -40 * 60),
        commit: nil,
        ci: "success",
        jobs: %{}
      },
      %{
        card: "conductor#3",
        merged_at: DateTime.add(@t0, -20 * 60),
        commit: nil,
        ci: "failure",
        jobs: %{}
      }
    ]

    :ok = StateKeeper.update(today(merges))
    {:ok, view, _html} = live(build_conn(), "/progress")
    _html = loaded(view)

    assert has_element?(view, "#performance", "last 24 hours")

    for {section, names} <- [
          {"speed", ~w(cards_merged queue_wait build_to_merge ci_rounds ci_round_minutes)},
          {"reliability",
           ~w(delays change_failure_rate owner_messages_per_card rule_breaks_per_100)}
        ],
        name <- names,
        do: assert(has_element?(view, "#performance-#{section} #measure-#{name}[data-measure]"))

    # At 10 AM no Card merged yet in its hour; in the last 24 hours, 1 of the 3 merges left master red.
    assert has_element?(view, "#measure-cards_merged-value", "0")
    assert has_element?(view, "#measure-change_failure_rate-value", "33")
    # No Card has a start in the Action log: its time from Build to merge is not measured.
    assert has_element?(view, "#measure-build_to_merge-value", "not measured")

    # Each hour of the last 24 hours is one tick of the chart, from 11 AM yesterday to 10 AM (conductor#619). The page
    # head counts the 3 merges, all after midnight.
    doc = LazyHTML.from_fragment(render(element(view, "#measure-cards_merged-chart")))
    assert doc |> LazyHTML.query("[data-tick]") |> Enum.count() == 24
    assert has_element?(view, "#merged-today", "3")

    # The dot, the label and the count share one centerline (conductor#667): the pill centers its items.
    assert has_element?(view, "div.items-center > #merged-today")
    refute has_element?(view, "div.items-baseline > #merged-today")
  end

  # The today Fact that the Measures Sensor sends at @t0: the last 24 hours, with `merges` (conductor#619).
  defp today(merges),
    do: %MeasureInputs{
      period: "last-24-hours",
      from: ~U[2026-12-06 16:00:00Z],
      to: @t0,
      merges: merges,
      owner_messages: []
    }

  # An Event of the EventBus, as the page gets it, then the page as it draws it after its load.
  defp read_again(view) do
    send(view.pid, {:event, :read_again})
    loaded(view)
  end
end
