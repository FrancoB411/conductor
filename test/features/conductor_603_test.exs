defmodule Conductor.Features.Conductor603Test do
  # dendral/conductor#603: the Progress page and the Controls page load their snapshot in the background, one load at a
  # time, so a slow StateKeeper or a burst of Events never freezes them.
  #
  # A suspended StateKeeper (`:sys.suspend/1`) stands in for a StateKeeper that takes 10 seconds for each read: a read
  # waits until the test resumes it, well within the 5 seconds of a call. A stopped StateKeeper stands in for one that
  # does not answer. `ConductorWeb.DisplayLoads` waits for each load and counts the loads with a call trace. Mimic, in
  # its global mode, holds the drawing of a graph and names the process of each read of the full-size scenarios: the
  # page's process and the task of its load read.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper, the test GitHost and the test Engineer are named processes, a call trace is global, and
  # Mimic's global mode replaces each function for every process.
  use Cabbage.Feature, async: false, file: "conductor-603.feature"
  use Mimic

  import Conductor.BoardActions, only: [drag_into_build: 1]
  import ConductorWeb.DisplayLoads
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.BoardActions
  alias Conductor.Core.Events.LimitChanged
  alias Conductor.Inputs.API.Queries
  alias Conductor.Inputs.API.Queries.Controls
  alias Conductor.Inputs.EngineerRuns
  alias Conductor.MilestoneWorld
  alias Conductor.Runtime.EventBus
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.Storage.FullRuns
  alias ConductorWeb.LaneComponents
  alias ConductorWeb.Progress
  alias ConductorWeb.ProgressRows

  @endpoint ConductorWeb.Endpoint

  # Mon 2026-12-07, 10:00 AM EST.
  @t0 ~U[2026-12-07 15:00:00Z]

  # Two running Engineers: the lower Card comes on top when the page loads.
  @first "conductor#60301"
  @second "conductor#60302"

  @event %LimitChanged{from: 3, to: 4, period: "2026-W49", text: "Raised."}

  # The panels of the Progress page.
  @panels ~w(owner-to-do tech-lead-to-do lanes milestones shipped performance)

  @queries [Queries.Controls, Queries.Lanes, Queries.Performance, Queries.Roadmap, Queries.ToDo]

  setup :set_mimic_global

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    :ok = Supervisor.terminate_child(Conductor.WorkSupervisor, StateKeeper)
    {:ok, _pid} = Supervisor.restart_child(Conductor.WorkSupervisor, StateKeeper)
    {:ok, _board} = BoardActions.start_board()
    Enum.each([@first, @second], &Fake.add_card/1)
    EngineerRuns.run([@first, @second], @t0, &drag_into_build/1)
    # A test that stops or suspends the StateKeeper gives it back, whether it passes or not.
    on_exit(fn -> resume_state_keeper() end)
    [conn: build_conn()]
  end

  # Scenario: The Owner opens the Progress page

  defgiven ~r/^the StateKeeper takes 10 seconds for each read\z/, _, _ do
    :ok = :sys.suspend(StateKeeper)
    :ok
  end

  # The When of the first two scenarios.
  defwhen ~r/^the Owner opens the Progress page\z/, _, %{conn: conn} do
    started = System.monotonic_time(:millisecond)
    {micros, {:ok, view, _html}} = :timer.tc(fn -> live(conn, "/progress") end)
    {:ok, %{view: view, micros: micros, started: started}}
  end

  defthen ~r/^the page shows a skeleton of each panel, marked "Loading", within 1 second\z/,
          _,
          %{view: view, micros: micros} do
    assert micros < 1_000_000, "the frame took #{div(micros, 1000)} ms"

    for panel <- @panels do
      assert has_element?(view, "##{panel}[aria-busy] [data-loading]", "Loading")
      assert has_element?(view, "##{panel} [data-skeleton]")
    end

    refute has_element?(view, lane(@first)), "no data before the load ends"
    :ok
  end

  defthen ~r/^each panel replaces its skeleton with its data when the load ends\z/, _, %{
    view: view
  } do
    :ok = :sys.resume(StateKeeper)
    _html = loaded(view)
    refute has_element?(view, "section[aria-busy]")
    refute has_element?(view, "[data-skeleton]")
    assert has_element?(view, lane(@first))
    assert has_element?(view, lane(@second))
    :ok
  end

  # Scenario: The page shows its data before it draws a graph

  defgiven ~r/^the roadmap holds 12 open milestones and 30 shipped milestones\z/, _, _ do
    # The Card on top, `@first`, is in milestone 1, so the tray under it links to the drawer of milestone 1.
    [{id, title, cards} | rest] = MilestoneWorld.full_size(@t0)
    MilestoneWorld.record([{id, title, Map.put(cards, @first, {true, []})} | rest])
    hold_drawings()
    :ok
  end

  defthen ~r/^the page shows every panel within 2 seconds, with no graph drawn\z/,
          _,
          %{view: view, started: started} do
    # The background drawing starts after the page showed its data (conductor#697), and the test holds it.
    assert_receive {:drawing, _drawing}, 5_000
    took = System.monotonic_time(:millisecond) - started
    assert took < 2_000, "the page took #{took} ms to show its panels"

    for panel <- @panels, do: assert(has_element?(view, "##{panel}"))
    # No panel waits on its data; each closed drawer holds the skeleton of its graph.
    refute has_element?(view, "section[aria-busy]")
    for row <- 1..12, do: assert(has_element?(view, "#milestone-#{row} [data-graph-pending]"))
    for row <- 1..30, do: assert(has_element?(view, "#shipped-#{row} [data-graph-pending]"))

    # No drawing, also of the drawer that the tray links to: the first one waits, and no other one started.
    refute_received {:drawing, _drawing}
    assert has_element?(view, ~s([data-tray] a[data-milestone-link][href="#milestone-1"]))
    refute has_element?(view, "[data-columns]")
    :ok
  end

  # Scenario: Every page keeps its load work budget at full size

  defgiven ~r/^the StateKeeper holds the data of 1,000 Card runs\z/, _, _ do
    MilestoneWorld.record(MilestoneWorld.full_size(@t0))
    FullRuns.insert(@t0)
    :ok
  end

  defwhen ~r/^CI mounts each page of Conductor\z/, _, _ do
    test = self()

    stub(
      LaneComponents,
      :graph_layouts,
      noting(test, LaneComponents, :graph_layouts, 1)
    )

    for {f, a} <- StateKeeper.__info__(:functions),
        a <= 3,
        do: stub(StateKeeper, f, noting(test, StateKeeper, f, a))

    for q <- @queries, {f, 1} <- q.__info__(:functions), do: stub(q, f, noting(test, q, f, 1))

    loads =
      for path <- page_routes() do
        {:ok, view, _html} = live(build_conn(), path)
        _html = loaded(view)
        {path, [test, view.pid], drain([])}
      end

    {:ok, %{loads: loads}}
  end

  defthen ~r/^the mount makes no StateKeeper read and draws no graph\z/, _, %{loads: loads} do
    assert "/progress" in Enum.map(loads, &elem(&1, 0))

    for {path, mounts, calls} <- loads do
      assert for({pid, read} <- calls, pid in mounts, do: read) == [], "the mount of #{path} read"
    end

    :ok
  end

  defthen ~r/^the background load makes at most one read of each Query\z/, _, %{loads: loads} do
    for {path, mounts, calls} <- loads do
      queries =
        for {pid, {q, _f, _role} = read} <- calls, pid not in mounts, q in @queries, do: read

      for {read, count} <- Enum.frequencies(queries),
          do: assert(count == 1, "the load of #{path} read #{inspect(read)} #{count} times")
    end

    :ok
  end

  # Scenario: A drawer shows a skeleton until its graph arrives

  defgiven ~r/^the Owner sees the Progress page\z/, _, %{conn: conn} do
    MilestoneWorld.record(MilestoneWorld.full_size(@t0))
    hold_drawings()
    {:ok, view, _html} = live(conn, "/progress")

    # The page shows its data, and draws the graph of milestone 1 in the background (conductor#697).
    assert_receive {:drawing, drawing}, 5_000
    {:ok, %{view: view, drawing: drawing}}
  end

  defwhen ~r/^the Owner opens the drawer of one milestone\z/, _, %{view: view} do
    # The browser opens the drawer, and the hook `ProgressMotion` asks the page for its graph.
    render_hook(view, "draw_graph", %{"id" => "milestone-1"})
    :ok
  end

  defthen ~r/^the drawer shows a skeleton, marked "Loading", at once\z/, _, %{view: view} do
    assert has_element?(view, "#milestone-1 [data-graph-pending] [data-loading]", "Loading")
    :ok
  end

  defthen ~r/^the drawer shows the graph when the server sends it\z/,
          _,
          %{view: view, drawing: drawing} do
    send(drawing, :draw)
    # The page took the graph, and draws the next one.
    assert_receive {:drawing, _next}, 5_000
    refute has_element?(view, "#milestone-1 [data-graph-pending]")

    assert view
           |> render()
           |> LazyHTML.from_fragment()
           |> LazyHTML.query("#milestone-1 [data-columns]")
           |> Enum.count() == 4

    # Each other drawer waits for its turn in the background.
    assert has_element?(view, "#milestone-2 [data-graph-pending]")
    :ok
  end

  # Scenario: A burst of Events arrives during a load
  # Scenario: The Owner presses a Lane card during a load

  # The Story says "the Progress page loads its data" as a Given of two scenarios, and as the When of "A load fails",
  # after the Given of that scenario opened the page. Cabbage matches a step by its words only, so one step does both.
  defgiven ~r/^the Progress page loads its data\z/, _, state do
    case state do
      # The When of "A load fails": the page is open, and an Event starts a load.
      %{view: view} ->
        :ok = EventBus.publish(@event)
        _html = loaded(view)
        :ok

      # The Given of the other two: a load that waits on the suspended StateKeeper.
      %{conn: conn} ->
        {:ok, %{view: load_waits(conn)}}
    end
  end

  defwhen ~r/^the EventBus sends 50 Events during that load\z/, _, %{view: view} do
    for _n <- 1..50, do: :ok = EventBus.publish(@event)
    # The page handles each Event at once, as its process waits on no read.
    _html = render(view)
    assert started({Progress, :load, 1}) == 0, "no second load while the first runs"
    :ok = :sys.resume(StateKeeper)
    _html = loaded(view)
    :ok
  end

  defthen ~r/^the page starts one more load after the first load ends\z/, _, _ do
    assert started({Progress, :load, 1}) == 1
    :ok
  end

  defthen ~r/^the page starts no other load\z/, _, %{view: view} do
    _html = loaded(view)
    assert started({Progress, :load, 1}) == 0
    :ok
  end

  defwhen ~r/^the Owner presses a Lane card\z/, _, %{view: view} do
    view |> element(lane(@second) <> " button") |> render_click()
    assert assert_patch(view) == "/progress?" <> URI.encode_query(top: @second)
    {:ok, %{view: view}}
  end

  defthen ~r/^the page puts that Card on top at once\z/, _, %{view: view} do
    # The load still waits on the suspended StateKeeper.
    assert loading?(view)
    assert has_element?(view, lane(@second) <> "[data-top]")
    refute has_element?(view, lane(@first) <> "[data-top]")

    # The end of the load keeps the pressed Card on top.
    :ok = :sys.resume(StateKeeper)
    _html = loaded(view)
    assert has_element?(view, lane(@second) <> "[data-top]")
    :ok
  end

  # Scenario: A load fails

  defgiven ~r/^the StateKeeper does not answer a read\z/, _, %{conn: conn} do
    {:ok, view, _html} = live(conn, "/progress")
    _html = loaded(view)
    assert has_element?(view, lane(@first))
    :ok = Supervisor.terminate_child(Conductor.WorkSupervisor, StateKeeper)
    {:ok, %{view: view}}
  end

  defthen ~r/^the page keeps the data that it read last, and it shows the error notice\z/,
          _,
          %{view: view} do
    assert has_element?(view, "#progress-error")
    assert has_element?(view, lane(@first))
    assert has_element?(view, lane(@second))
    :ok
  end

  # Scenario: The Controls page gets a burst of Events

  defgiven ~r/^the Controls page reads its data\z/, _, %{conn: conn} do
    {:ok, view, _html} = live(conn, "/controls")
    _html = loaded(view)
    assert has_element?(view, "#engineer-limit")

    count_calls({Controls, :run, 1})
    :ok = :sys.suspend(StateKeeper)
    :ok = EventBus.publish(@event)
    assert_receive {:trace, _pid, :call, {Controls, :run, _args}}, 1_000
    {:ok, %{view: view}}
  end

  defwhen ~r/^the EventBus sends 50 Events during that read\z/, _, %{view: view} do
    for _n <- 1..50, do: :ok = EventBus.publish(@event)
    _html = render(view)
    assert started({Controls, :run, 1}) == 0, "no second read while the first runs"
    :ok = :sys.resume(StateKeeper)
    _html = loaded(view)
    :ok
  end

  defthen ~r/^the page starts one more read after the first read ends\z/, _, %{view: view} do
    assert started({Controls, :run, 1}) == 1
    assert has_element?(view, "#engineer-limit")
    :ok
  end

  # Opens the Progress page, and starts a load that waits on the suspended StateKeeper, after the first load ended.
  defp load_waits(conn) do
    {:ok, view, _html} = live(conn, "/progress")
    _html = loaded(view)
    assert has_element?(view, lane(@first) <> "[data-top]")

    count_calls({Progress, :load, 1})
    :ok = :sys.suspend(StateKeeper)
    :ok = EventBus.publish(@event)
    assert_receive {:trace, _pid, :call, {Progress, :load, _args}}, 1_000
    view
  end

  # Each drawing of a graph tells the test its process, and waits until the test lets it go, so the test sees the page
  # before the graph arrives.
  defp hold_drawings do
    test = self()

    stub(LaneComponents, :graph_layouts, fn graph ->
      send(test, {:drawing, self()})

      receive do
        :draw -> call_original(LaneComponents, :graph_layouts, [graph])
      end
    end)
  end

  # A stub of `module.function/arity` that tells the test its process and its read, then calls the real function.
  defp noting(test, module, function, 0),
    do: fn -> note(test, module, function, []) end

  defp noting(test, module, function, 1),
    do: fn a -> note(test, module, function, [a]) end

  defp noting(test, module, function, 2),
    do: fn a, b -> note(test, module, function, [a, b]) end

  defp noting(test, module, function, 3),
    do: fn a, b, c -> note(test, module, function, [a, b, c]) end

  defp note(test, module, function, args) do
    roles = for %Conductor.Scope{role: role} <- args, do: role
    send(test, {:read, self(), {module, function, roles}})
    call_original(module, function, args)
  end

  defp drain(reads) do
    receive do
      {:read, pid, read} -> drain([{pid, read} | reads])
    after
      0 -> Enum.reverse(reads)
    end
  end

  # The Lane card of `card` in the stack of the Engineers panel.
  defp lane(card), do: "#lanes-stack-" <> ProgressRows.dom(card)

  # Gives back a suspended or a stopped StateKeeper.
  defp resume_state_keeper do
    case Process.whereis(StateKeeper) do
      nil -> {:ok, _pid} = Supervisor.restart_child(Conductor.WorkSupervisor, StateKeeper)
      pid -> :sys.resume(pid)
    end
  catch
    # A StateKeeper that runs and is not suspended.
    :error, _reason -> :ok
  end
end
