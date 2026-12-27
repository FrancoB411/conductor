defmodule Conductor.Features.Conductor685Test do
  # conductor#685: after a start or a Deploy, the Performance tray says that it loads until the Measures Sensor's first
  # read since the start. Then it fills with no reload. A value that no Sensor read since the start is unknown, not
  # empty, so the tray shows no "not measured" and "Merged today" shows no 0 before that read.
  # The setup restarts the StateKeeper, as a start or a Deploy does: it holds no today Fact and no Clock Fact. The
  # real Measures Sensor reads the test GitHost, and the Owner opens the page through the real Endpoint. Each Then step
  # reads the tray by its element ids.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper and the test GitHost are named processes.
  use Cabbage.Feature, async: false, file: "conductor-685.feature"

  import Phoenix.ConnTest
  import Phoenix.LiveViewTest
  import ConductorWeb.DisplayLoads, only: [loaded: 1]
  use Conductor.MeasuresWorld

  alias Conductor.Adapters.GitHost
  alias Conductor.BoardActions
  alias Conductor.Inputs.API.Queries.Performance
  alias Conductor.Inputs.MeasuresPass
  alias Conductor.Inputs.SensorLoops
  alias Conductor.Inputs.StopsPass
  alias Conductor.Scope
  alias Conductor.Test.LinuxUserHeader

  @endpoint ConductorWeb.Endpoint

  # Mon 2026-12-21, 5:00 PM EST: the time of the first Clock Fact after the start.
  @now ~U[2026-12-21 22:00:00Z]

  @names ~w(cards_merged queue_wait build_to_merge ci_rounds ci_round_minutes page_load delays) ++
           ~w(change_failure_rate owner_messages_per_card rule_breaks_per_100)

  # The sections that the Measures Sensor fills. The CI Sensor fills two charts of the section Capacity (conductor#732).
  @trays ~w(#performance-speed #performance-reliability)

  setup tags do
    # `setup_sandbox/1` restarts the StateKeeper, as a start does.
    Conductor.DataCase.setup_sandbox(tags)
    {:ok, _card} = BoardActions.start_board()

    # No session wrote a text, for the loop of the Measures Sensor in its own process too (conductor#596).
    Mimic.set_mimic_global()
    Mimic.stub(GitHost, :texts, fn _from, _to -> {:ok, []} end)
    # Gitea merged 2 Cards today, before the start.
    for minutes <- [30, 90], do: cards(1) |> hd() |> merged(DateTime.add(@now, -minutes * 60))
    %{conn: build_conn()}
  end

  # Scenario: The tray before the first read

  defgiven ~r/^Conductor started less than one read ago\z/, _, _context do
    # The Clock sent its first Fact; the Measures Sensor did not read yet.
    :ok = StopsPass.run(@now)
    :ok
  end

  defwhen ~r/^the Owner opens the Progress page\z/, _, %{conn: conn} do
    {:ok, %{view: open(conn)}}
  end

  defthen ~r/^each chart of the tray shows "reading the last 24 hours" with a quiet animation\z/,
          _,
          %{view: view} do
    for name <- @names do
      assert has_element?(
               view,
               "#measure-#{name}-value[data-loading]",
               "reading the last 24 hours"
             ),
             "the chart of #{name} does not say that it loads"

      assert has_element?(view, "#measure-#{name}-value [data-pulse]"),
             "the chart of #{name} has no quiet animation"
    end

    :ok
  end

  defthen ~r/^no chart shows "not measured"\z/, _, %{view: view} do
    # The info pop-up of a chart may name "not measured" in its caveat; the value and the note of a chart may not.
    for name <- @names, part <- ["value", "note"] do
      refute has_element?(view, "#measure-#{name}-#{part}", "not measured")
      refute has_element?(view, "#measure-#{name}-#{part}", "not counted yet")
    end

    :ok
  end

  defthen ~r/^"Merged today" shows a loading state, not 0\z/, _, %{view: view} do
    assert has_element?(view, "#merged-today[data-loading]")
    refute has_element?(view, "#merged-today", "0")
    :ok
  end

  # Scenario: The first read arrives while the page is open

  defgiven ~r/^the Progress page is open and the tray is loading\z/, _, %{conn: conn} do
    :ok = StopsPass.run(@now)
    view = open(conn)
    assert has_element?(view, "#measure-cards_merged-value[data-loading]")
    {:ok, %{view: view}}
  end

  defwhen ~r/^the Measures Sensor's first read reaches the StateKeeper\z/, _, _context do
    # The StateKeeper publishes the `MeasuresChanged` Event of the first today Fact.
    MeasuresPass.run(DateTime.add(@now, 60))
    :ok
  end

  defthen ~r/^each chart and "Merged today" fill with no reload\z/, _, %{view: view} do
    # The same view: the page loads its snapshot again at the Event, with no new `live/2`.
    _html = loaded(view)
    for tray <- @trays, do: refute(has_element?(view, "#{tray} [data-loading]"))
    assert has_element?(view, "#measure-cards_merged-chart [data-run]")
    assert has_element?(view, "#merged-today[data-roll='2']", "2")
    :ok
  end

  # Scenario: The first read waits for the Clock

  defgiven ~r/^Conductor started and no Clock Fact arrived yet\z/, _, _context do
    # The setup restarted the StateKeeper, and no Clock Fact came since.
    {:ok, %{started: System.monotonic_time(:millisecond)}}
  end

  defwhen ~r/^the Measures Sensor reads at start\z/, _, _context do
    # The app's loop of the Measures Sensor ticks once, as at a start.
    loop = SensorLoops.start(:measures, 60_000)
    {:ok, %{read: Task.async(fn -> Periodic.Test.sync_tick(loop, 60_000) end)}}
  end

  defthen ~r/^the read is kept and recorded at the first Clock Fact, or the Sensor reads again right after it\z/,
          _,
          %{read: read} do
    # The Sensor waits: it sent nothing before the Clock Fact.
    assert {:ok, %{hours: []}} = today()
    :ok = StopsPass.run(@now)
    assert Task.await(read, 60_000) == {:ok, :normal}
    :ok
  end

  defthen ~r/^the tray fills within one minute of the start\z/,
          _,
          %{conn: conn, started: started} do
    assert {:ok, %{hours: [_ | _]}} = today()
    view = open(conn)
    for tray <- @trays, do: refute(has_element?(view, "#{tray} [data-loading]"))
    assert has_element?(view, "#merged-today", "2")
    assert System.monotonic_time(:millisecond) - started < 60_000
    :ok
  end

  # Scenario: A measure with no data

  defgiven ~r/^the Measures Sensor read the window\z/, _, _context do
    MeasuresPass.run(@now)
    :ok
  end

  defgiven ~r/^a measure has no value in it\z/, _, _context do
    # The Action log holds no start of an Engineer of the merges, so "Build to merge" has no value.
    assert {:ok, today} = today()
    assert value_at(today, List.last(today.hours).at, "build_to_merge") == :not_measured
    :ok
  end

  defthen ~r/^that chart shows "not measured"\z/, _, %{view: view} do
    assert has_element?(view, "#measure-build_to_merge-value", "not measured")
    refute has_element?(view, "#measure-build_to_merge-value[data-loading]")
    :ok
  end

  # The Owner opens the page, and the page loads its snapshot.
  defp open(conn) do
    {:ok, view, _html} = live(conn, "/progress")
    _html = loaded(view)
    view
  end

  defp today, do: Performance.today(Scope.for_account(LinuxUserHeader.owner(), :owner))
end
