defmodule Conductor.Features.Conductor603Test do
  # dendral/conductor#603: the Progress page and the Controls page load their snapshot in the background, one load at a
  # time, so a slow StateKeeper or a burst of Events never freezes them.
  #
  # A suspended StateKeeper (`:sys.suspend/1`) stands in for a StateKeeper that takes 10 seconds for each read: a read
  # waits until the test resumes it, well within the 5 seconds of a call. A stopped StateKeeper stands in for one that
  # does not answer. `ConductorWeb.DisplayLoads` waits for each load and counts the loads with a call trace.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper, the test GitHost and the test Engineer are named processes, and a call trace is global.
  use Cabbage.Feature, async: false, file: "conductor-603.feature"

  import Conductor.BoardActions, only: [drag_into_build: 1]
  import ConductorWeb.DisplayLoads
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.BoardActions
  alias Conductor.Core.Events.LimitChanged
  alias Conductor.Inputs.API.Queries.Controls
  alias Conductor.Inputs.EngineerRuns
  alias Conductor.Runtime.EventBus
  alias Conductor.Runtime.StateKeeper
  alias ConductorWeb.Progress
  alias ConductorWeb.ProgressRows

  @endpoint ConductorWeb.Endpoint

  # Mon 2026-12-07, 10:00 AM EST.
  @t0 ~U[2026-12-07 15:00:00Z]

  # Two running Engineers: the lower Card comes on top when the page loads.
  @first "conductor#60301"
  @second "conductor#60302"

  @event %LimitChanged{from: 3, to: 4, period: "2026-W49", text: "Raised."}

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

  defwhen ~r/^the Owner opens the Progress page\z/, _, %{conn: conn} do
    {micros, {:ok, view, _html}} = :timer.tc(fn -> live(conn, "/progress") end)
    {:ok, %{view: view, micros: micros}}
  end

  defthen ~r/^the page shows its frame within 1 second\z/, _, %{view: view, micros: micros} do
    assert micros < 1_000_000, "the frame took #{div(micros, 1000)} ms"
    assert has_element?(view, "#lanes")
    assert has_element?(view, "#performance")
    refute has_element?(view, lane(@first)), "no data before the load ends"
    :ok
  end

  defthen ~r/^the page shows the data when the load ends\z/, _, %{view: view} do
    :ok = :sys.resume(StateKeeper)
    _html = loaded(view)
    assert has_element?(view, lane(@first))
    assert has_element?(view, lane(@second))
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
