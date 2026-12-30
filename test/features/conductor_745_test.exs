defmodule Conductor.Features.Conductor745Test do
  # conductor#745: after a start or a Deploy, the Milestones panel and the Shipped panel say that they load until the
  # GitHost Sensor's first read of the milestones. Then they fill with no reload. A value that no Sensor read since the
  # start is unknown, not empty, so neither panel says that no milestone exists before that read.
  # The setup restarts the StateKeeper, as a start or a Deploy does: it holds no `Dependencies` Fact. The real GitHost
  # Sensor reads the test GitHost, and the Owner opens the page through the real Endpoint.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper and the test GitHost are named processes, and the test names the roadmap in the app's
  # config.
  use Cabbage.Feature, async: false, file: "conductor-745.feature"

  import Phoenix.ConnTest
  import Phoenix.LiveViewTest
  import ConductorWeb.DisplayLoads, only: [loaded: 1]

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.BoardActions
  alias Conductor.Inputs.Sensors.GitHost, as: GitHostSensor

  @endpoint ConductorWeb.Endpoint

  @open "Show the true state"
  @closed "Ship the first version"

  setup tags do
    # `setup_sandbox/1` restarts the StateKeeper, as a start does.
    Conductor.DataCase.setup_sandbox(tags)
    Twin.new_org()
    BoardActions.use_git_host(Gitea)

    saved = Application.get_env(:conductor, :roadmap)
    on_exit(fn -> Application.put_env(:conductor, :roadmap, saved) end)

    Application.put_env(:conductor, :roadmap,
      repo: "conductor",
      milestone: @closed,
      branch: "roadmap-graph",
      path: "ROADMAP-GRAPH.md"
    )

    # Gitea holds one closed milestone before the start.
    milestone(74_501, @closed)
    Twin.take_off_board("conductor#74501")
    Twin.close("conductor#74501")
    Twin.close_milestone("conductor", @closed, ~U[2026-12-16 18:00:00Z])

    %{conn: build_conn()}
  end

  # Scenario: The Owner opens the page before the first read

  defgiven ~r/^Conductor started, and it has not read the milestones yet\z/, _, _context do
    # The setup restarted the StateKeeper, and the GitHost Sensor read nothing since.
    :ok
  end

  defwhen ~r/^the Owner opens the Progress page\z/, _, %{conn: conn} do
    {:ok, %{view: open(conn)}}
  end

  defthen ~r/^the panels "Milestones" and "Shipped" say "Loading"\z/, _, %{view: view} do
    assert_loading(view)
    :ok
  end

  defthen ~r/^no panel says "No open milestone." or "No shipped milestone."\z/, _, %{view: view} do
    refute has_element?(view, "section", "No open milestone.")
    refute has_element?(view, "section", "No shipped milestone.")
    :ok
  end

  # Scenario: The first read comes while the page is open

  defgiven ~r/^the page is open and the two panels say "Loading"\z/, _, %{conn: conn} do
    milestone(74_502, @open)
    view = open(conn)
    assert_loading(view)
    {:ok, %{view: view}}
  end

  defwhen ~r/^Conductor reads the milestones\z/, _, _context do
    # The StateKeeper publishes the `DependenciesChanged` Event of the first `Dependencies` Fact.
    :ok = GitHostSensor.read_dependencies()
    :ok
  end

  defthen ~r/^the two panels show them with no reload\z/, _, %{view: view} do
    # The same view: the page loads its snapshot again at the Event, with no new `live/2`.
    _html = loaded(view)
    refute has_element?(view, "#milestones[aria-busy]")
    refute has_element?(view, "#shipped[aria-busy]")
    assert has_element?(view, "#milestones summary [data-name]", @open)
    assert has_element?(view, "#shipped summary [data-name]", @closed)
    :ok
  end

  # Scenario: The project has no open milestone

  defgiven ~r/^Conductor read the milestones, and none is open\z/, _, _context do
    :ok = GitHostSensor.read_dependencies()
    :ok
  end

  defthen ~r/^the panel "Milestones" says "No open milestone."\z/, _, %{view: view} do
    assert has_element?(view, "#milestones", "No open milestone.")
    refute has_element?(view, "#milestones [data-loading]")
    assert has_element?(view, "#shipped summary [data-name]", @closed)
    :ok
  end

  # Scenario: The config names no roadmap

  defgiven ~r/^a Conductor whose config names no roadmap, so it never reads milestones\z/,
           _,
           _context do
    Application.put_env(:conductor, :roadmap, nil)
    :ok
  end

  defthen ~r/^the panel "Milestones" says "No open milestone.", and does not load with no end\z/,
          _,
          %{view: view} do
    assert has_element?(view, "#milestones", "No open milestone.")
    refute has_element?(view, "#milestones [data-loading]")
    refute has_element?(view, "#shipped [data-loading]")
    :ok
  end

  defp assert_loading(view) do
    for panel <- ~w(milestones shipped) do
      assert has_element?(view, "##{panel}[aria-busy=true] [data-loading]", "Loading"),
             "the panel #{panel} does not say that it loads"
    end

    # The first load of the page ended, so the panels wait for the milestones, not for the page.
    refute has_element?(view, "#lanes [data-loading]")
  end

  # Gitea holds the milestone `title` with one Card.
  defp milestone(number, title) do
    card = "conductor##{number}"
    Twin.put_card(card)
    Twin.hold_milestone("conductor", number, title, [card])
  end

  # The Owner opens the page, and the page loads its snapshot.
  defp open(conn) do
    {:ok, view, _html} = live(conn, "/progress")
    _html = loaded(view)
    view
  end
end
