defmodule Conductor.Features.Conductor499Test do
  # dendral/conductor#499: below the Milestones panel, the Progress page shows a Shipped panel. It lists each closed
  # milestone, newest close first, each in a closed drawer with its close date, and the drawer holds the dependency
  # graph that the milestone had while it was open.
  #
  # The real GitHost Sensor reads the Fake GitHost (`Sensors.GitHost.read_dependencies/0`), the StateKeeper keeps the
  # `Dependencies` Fact, and the scenarios open the page through the real Endpoint (Phoenix.LiveViewTest). The roll of
  # a drawer is the page's script (`assets/js/progress_motion.js`), which rolls each drawer that holds
  # `[data-drawer-clip]`; test/visual/progress.spec.mjs draws the panel in a browser.
  #
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper and the test GitHost are named processes, and the test names the roadmap milestone in
  # the app's config.
  use Cabbage.Feature, async: false, file: "conductor-499.feature"

  import Conductor.BoardActions, only: [start_board: 0]
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest
  import ConductorWeb.DisplayLoads, only: [loaded: 1]

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.Inputs.Sensors.GitHost, as: GitHostSensor
  alias Conductor.Runtime.StateKeeper

  @endpoint ConductorWeb.Endpoint

  @cli "See all commands in dendral CLI"
  @anywhere "Franco reaches everything from anywhere"
  @graph "Ship the graph"

  # The Cards of @cli: #11 and #12 wait on #10. Each is closed.
  @cli_cards ~w(dendral-cli#10 dendral-cli#11 dendral-cli#12)
  @anywhere_cards ~w(Dendral-Platform#800 Dendral-Platform#801)

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    :ok = Supervisor.terminate_child(Conductor.WorkSupervisor, StateKeeper)
    {:ok, _pid} = Supervisor.restart_child(Conductor.WorkSupervisor, StateKeeper)
    {:ok, _board} = start_board()

    saved = Application.get_env(:conductor, :roadmap)

    Application.put_env(:conductor, :roadmap,
      repo: "conductor",
      milestone: "Roadmap",
      branch: "roadmap-graph",
      path: "ROADMAP-GRAPH.md"
    )

    on_exit(fn -> Application.put_env(:conductor, :roadmap, saved) end)
    [conn: build_conn()]
  end

  # Scenario: Franco sees the Shipped panel

  defgiven ~r/^the milestones "(?<first>[^"]+)" and "(?<second>[^"]+)" are closed\z/,
           %{first: @cli, second: @anywhere},
           _ do
    shipped()
    {:ok, %{}}
  end

  defwhen ~r/^Franco opens the Progress page\z/, _, %{conn: conn} do
    :ok = GitHostSensor.read_dependencies()
    {:ok, %{doc: page(conn)}}
  end

  defthen ~r/^a Shipped panel below the Milestones panel lists both, newest close first, each with its close date and its done\/total count\z/,
          _,
          %{doc: doc} do
    panels = doc |> LazyHTML.query("section[id]") |> LazyHTML.attribute("id")

    assert Enum.drop_while(panels, &(&1 != "milestones")) |> Enum.take(2) == [
             "milestones",
             "shipped"
           ]

    assert doc |> LazyHTML.query("#shipped header h2") |> text() == "Shipped"

    rows =
      for summary <- doc |> LazyHTML.query("#shipped summary") |> Enum.to_list() do
        {text(summary, "[data-name]"), text(summary, "[data-closed-on]"),
         text(summary, "[data-count]")}
      end

    # The Owner's dates: 2026-12-16 18:00 UTC is 1 PM, 2026-12-12 03:00 UTC is still 2026-12-11 on the Owner's wall.
    assert rows == [
             {@cli, "Dec 16, 2026", "3/3"},
             {@anywhere, "Dec 11, 2026", "2/2"}
           ]

    # The Milestones panel holds neither.
    refute doc |> LazyHTML.query("#milestones") |> text() =~ @cli
    refute doc |> LazyHTML.query("#milestones") |> text() =~ @anywhere
    :ok
  end

  # Scenario: Franco opens a shipped milestone

  defgiven ~r/^the Shipped panel\z/, _, %{conn: conn} do
    shipped()
    :ok = GitHostSensor.read_dependencies()
    {:ok, view, _html} = live(conn, "/progress")
    _html = loaded(view)

    # The drawer opens in the browser, and the hook `ProgressMotion` asks the page for its graph (conductor#603).
    render_hook(view, "draw_graph", %{"id" => "shipped-1"})
    {:ok, %{doc: LazyHTML.from_fragment(loaded(view))}}
  end

  defwhen ~r/^Franco presses the head of "(?<title>[^"]+)"\z/, %{title: @cli}, %{doc: doc} do
    [drawer] = doc |> LazyHTML.query("#shipped-1") |> Enum.to_list()
    assert text(drawer, "summary [data-name]") == @cli

    # A press on the head of a closed `details` opens it, and the page's script rolls the clip of each drawer.
    assert LazyHTML.attribute(drawer, "open") == []
    assert drawer |> LazyHTML.query("summary") |> Enum.count() == 1
    assert drawer |> LazyHTML.query("[data-drawer-clip]") |> Enum.count() == 1
    {:ok, %{drawer: drawer}}
  end

  defthen ~r/^its drawer rolls open to its dependency graph, with each Card in the Done state\z/,
          _,
          %{drawer: drawer} do
    drawings = drawer |> LazyHTML.query("[data-columns]") |> Enum.to_list()
    assert length(drawings) == 4

    for drawing <- drawings do
      nodes =
        drawing |> LazyHTML.query("[data-graph-node]") |> LazyHTML.attribute("data-graph-node")

      assert Enum.sort(nodes) == Enum.sort(@cli_cards)

      assert drawing |> LazyHTML.query("[data-graph-card]") |> LazyHTML.attribute("data-state") ==
               ["done", "done", "done"]

      assert drawing |> LazyHTML.query("[data-milestone-node]") |> Enum.count() == 1
    end

    :ok
  end

  # Scenario: The Owner closes a milestone

  defgiven ~r/^an open milestone in the Milestones panel\z/, _, %{conn: conn} do
    shipped()
    Fake.add_card("conductor#40")
    Fake.add_milestone("conductor", 40, "", ["conductor#40"])
    Fake.name_milestone("conductor", 40, @graph)
    :ok = GitHostSensor.read_dependencies()

    assert @graph in names(page(conn), "#milestones")
    {:ok, %{}}
  end

  defwhen ~r/^the Owner closes it in Gitea\z/, _, _ do
    Fake.close("conductor#40")
    Fake.close_milestone_at("conductor", 40, ~U[2026-12-19 15:00:00Z])
    :ok
  end

  defthen ~r/^it leaves the Milestones panel and shows at the top of the Shipped panel within one read of the GitHost Sensor\z/,
          _,
          %{conn: conn} do
    :ok = GitHostSensor.read_dependencies()
    doc = page(conn)

    refute @graph in names(doc, "#milestones")
    assert names(doc, "#shipped") == [@graph, @cli, @anywhere]
    :ok
  end

  # Scenario: One title in two repos

  defgiven ~r/^the milestone "(?<title>[^"]+)" in conductor is closed and in Dendral-Platform is open\z/,
           %{title: @graph},
           _ do
    Fake.add_card("conductor#50")
    Fake.add_card("Dendral-Platform#50")
    Fake.close("conductor#50")
    Fake.add_milestone("conductor", 50, "", ["conductor#50"])
    Fake.name_milestone("conductor", 50, @graph)
    Fake.close_milestone_at("conductor", 50, ~U[2026-12-14 15:00:00Z])
    Fake.add_milestone("Dendral-Platform", 51, "", ["Dendral-Platform#50"])
    Fake.name_milestone("Dendral-Platform", 51, @graph)
    {:ok, %{}}
  end

  defthen ~r/^"(?<title>[^"]+)" shows in the Milestones panel only\z/, %{title: @graph}, %{
    doc: doc
  } do
    assert @graph in names(doc, "#milestones")
    assert names(doc, "#shipped") == []

    # The milestone counts the Cards of both repos: 1 of 2 done.
    [drawer] =
      doc
      |> LazyHTML.query("#milestones summary")
      |> Enum.filter(&(text(&1, "[data-name]") == @graph))

    assert text(drawer, "[data-count]") == "1/2"
    :ok
  end

  # The two closed milestones of the Owner's chat, in two repos, each Card closed.
  defp shipped do
    for card <- @cli_cards ++ @anywhere_cards do
      Fake.add_card(card)
      Fake.take_off_board(card)
      Fake.close(card)
    end

    Fake.link_blocker("dendral-cli#11", "dendral-cli#10")
    Fake.link_blocker("dendral-cli#12", "dendral-cli#10")

    Fake.add_milestone("dendral-cli", 3, "", @cli_cards)
    Fake.name_milestone("dendral-cli", 3, @cli)
    Fake.close_milestone_at("dendral-cli", 3, ~U[2026-12-16 18:00:00Z])

    Fake.add_milestone("Dendral-Platform", 12, "", @anywhere_cards)
    Fake.name_milestone("Dendral-Platform", 12, @anywhere)
    Fake.close_milestone_at("Dendral-Platform", 12, ~U[2026-12-12 03:00:00Z])
  end

  defp page(conn) do
    {:ok, view, _html} = live(conn, "/progress")
    _html = loaded(view)
    LazyHTML.from_fragment(render(view))
  end

  defp names(doc, panel),
    do:
      doc
      |> LazyHTML.query("#{panel} summary [data-name]")
      |> Enum.map(&String.trim(LazyHTML.text(&1)))

  defp text(node), do: node |> LazyHTML.text() |> String.trim()
  defp text(node, selector), do: node |> LazyHTML.query(selector) |> text()
end
