defmodule Conductor.Features.Conductor427Test do
  # dendral/conductor#427: the Progress page stacks the Lane cards of the running Engineers, and the tray under the top
  # Lane card draws its Card with the Cards it waits on and the Cards that wait on it, with the milestone's name, its
  # progress bar and its link, as the approved design test/visual/designs/progress-lanes.html (v39) draws them.
  # The scenarios run as those of conductor#182: the board reconcile on the test GitHost, the hooks of each Engineer,
  # and a Poller pass at a fixed time. The Dependencies Fact is recorded data, as the GitHost Sensor writes it. The
  # Owner opens the page through the real Endpoint (Phoenix.LiveViewTest). The phone scenario saves the page with the
  # app's stylesheet and opens it at 390 px in the pinned browser (test/visual/drawer_fits.mjs).
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper, the test GitHost and the test Engineer are named processes.
  use Cabbage.Feature, async: false, file: "conductor-427.feature"

  import Conductor.BoardActions, only: [drag_into_build: 1, reconcile: 0]
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest
  import ConductorWeb.DisplayLoads, only: [loaded: 1, open_drawer: 2]

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.BoardActions
  alias Conductor.BrowserAssets
  alias Conductor.Core.Facts.Dependencies
  alias Conductor.Inputs.HookPass
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.StateKeeper
  alias ConductorWeb.ProgressPages

  @endpoint ConductorWeb.Endpoint

  # Mon 2026-12-07, 10:00 AM EST.
  @t0 ~U[2026-12-07 15:00:00Z]

  @visual Path.expand("../visual", __DIR__)

  # The link of the milestone page, as the GitHost Adapter gives it in the milestone of the Dependencies Fact.
  @milestone_url "https://git.example.org/dendral/conductor/milestone/9"

  # The open Cards of the milestone and the Cards each waits on.
  @open %{
    "conductor#430" => [],
    "conductor#431" => ["conductor#430"],
    "conductor#432" => ["conductor#430"],
    "conductor#433" => ["conductor#431"],
    "conductor#434" => []
  }

  # A fresh StateKeeper for each scenario: it keeps the Cards and the newest Dependencies Fact in memory. Cabbage runs
  # the Background before this setup, so the Given steps of each scenario record the Dependencies Fact (`run/2`).
  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    :ok = Supervisor.terminate_child(Conductor.WorkSupervisor, StateKeeper)
    {:ok, _pid} = Supervisor.restart_child(Conductor.WorkSupervisor, StateKeeper)
    {:ok, _board} = BoardActions.start_board()
    for card <- Map.keys(@open), do: Fake.add_card(card)
    [conn: build_conn()]
  end

  # Background

  defgiven ~r/^the roadmap milestone "Release 2" has 7 Cards, 2 closed and 5 open\z/, _, _ do
    {:ok, %{open: @open}}
  end

  defgiven ~r/^conductor#431 and conductor#432 wait on conductor#430\z/, _, %{open: open} do
    assert open["conductor#431"] == ["conductor#430"]
    assert open["conductor#432"] == ["conductor#430"]
    :ok
  end

  defgiven ~r/^conductor#433 waits on conductor#431\z/, _, %{open: open} do
    assert open["conductor#433"] == ["conductor#431"]
    :ok
  end

  # Scenario: The graph fits a phone screen (tagged e2e: a real browser draws the page at 390 px). Card 485 moved the
  # graph from the tray into the drawer of the milestone.

  defgiven ~r/^an Engineer works on conductor#431\z/, _, _ do
    run(["conductor#431"])
    :ok
  end

  defwhen ~r/^the Owner opens the Progress page at 390 px wide\z/, _, %{conn: conn} do
    {:ok, view, _html} = live(conn, "/progress")
    _html = loaded(view)

    # The browser opens the drawer, and the drawer asks the page for its graph (conductor#603).
    doc = LazyHTML.from_fragment(open_drawer(view, "milestone-1"))

    # The page as the browser gets it, with the app's stylesheet, opened at 390 px with its drawer open by
    # test/visual/drawer_fits.mjs.
    BrowserAssets.stylesheet()
    file = ProgressPages.save_page("progress-427.html", render(view))

    {output, status} =
      System.cmd("node", ["drawer_fits.mjs", file, "#milestone-1"],
        cd: @visual,
        stderr_to_stdout: true
      )

    assert status == 0, output
    fits = output |> String.split("\n", trim: true) |> List.last() |> Jason.decode!()
    {:ok, %{doc: doc, fits: fits}}
  end

  defthen ~r/^the drawer of "Release 2" draws conductor#430, which conductor#431 waits on, and conductor#433, which waits on conductor#431\z/,
          _,
          %{doc: doc} do
    assert_drawer(doc, "conductor#431", waits_on: ["conductor#430"], waited_by: ["conductor#433"])
    :ok
  end

  # Each line runs from point to point across or down, with a round corner at each turn: each straight run of a path
  # keeps its left edge or its height.
  defthen ~r/^each line is made of horizontal and vertical segments only\z/, _, %{
    doc: doc,
    fits: fits
  } do
    paths = doc |> drawer() |> LazyHTML.query("path[data-graph-edge]") |> LazyHTML.attribute("d")
    assert paths != []

    for d <- paths do
      for [{x1, y1}, {x2, y2}] <- runs(d),
          do: assert(x1 == x2 or y1 == y2, "the line #{d} goes across or down only")
    end

    assert fits["cards"] != [], "the drawer draws its Cards at 390 px"
    :ok
  end

  defthen ~r/^the drawer is no wider than the screen\z/, _, %{fits: fits} do
    assert fits["scrollWidth"] <= fits["width"], "the page scrolls sideways: #{inspect(fits)}"
    assert fits["drawer"]["right"] <= fits["width"]
    assert fits["drawer"]["left"] >= 0
    assert fits["scrollers"] == []
    :ok
  end

  defthen ~r/^the drawer's progress bar reads "2\/7"\z/, _, %{doc: doc} do
    drawer = drawer(doc)

    assert drawer |> LazyHTML.query("summary [data-count]") |> LazyHTML.text() |> String.trim() ==
             "2/7"

    [bar] =
      drawer
      |> LazyHTML.query("summary svg[data-milestone-bar] rect[data-bar-done]")
      |> Enum.to_list()

    # 2 of 7 closed: the green part of the bar.
    assert LazyHTML.attribute(bar, "width") == ["28.571%"]
    :ok
  end

  defthen ~r/^the milestone node "Release 2" opens the milestone page in the GitHost\z/, _, %{
    doc: doc
  } do
    nodes = doc |> drawer() |> LazyHTML.query("a[data-milestone-node]") |> Enum.to_list()
    assert length(nodes) == 4

    for node <- nodes do
      assert String.trim(LazyHTML.text(node)) == "Release 2"
      assert LazyHTML.attribute(node, "href") == [@milestone_url]
    end

    :ok
  end

  # Scenario: The Lane cards stack

  defgiven ~r/^Engineers work on conductor#430, conductor#431 and conductor#432, and conductor#432 is stopped\z/,
           _,
           _ do
    run(["conductor#430", "conductor#431", "conductor#432"], stopped: ["conductor#432"])
    :ok
  end

  defwhen ~r/^the Owner opens the Progress page\z/, _, %{conn: conn} do
    {:ok, view, _html} = live(conn, "/progress")
    _html = loaded(view)
    {:ok, %{view: view}}
  end

  defthen ~r/^the three Lane cards overlap, and each shows its Card number and its status\z/,
          _,
          %{view: view} do
    doc = LazyHTML.from_fragment(render(view))
    articles = doc |> LazyHTML.query("#lanes-stack > article") |> Enum.to_list()
    assert length(articles) == 3

    for {article, n} <- Enum.zip(articles, ~w(430 431 432)) do
      # Each card overlaps the one before it by its corner radius (the stack of conductor#453).
      assert "-mt-(--radius-box)" in classes(article)
      assert article |> LazyHTML.query("button > span.font-mono") |> LazyHTML.text() =~ "##{n}"
    end

    pills = for article <- articles, do: pill(article)
    assert pills == ["Working", "Working", "CI"]
    :ok
  end

  defthen ~r/^only the top Lane card shows its title\z/, _, %{view: view} do
    doc = LazyHTML.from_fragment(render(view))
    assert top(doc) == "lanes-stack-conductor-430"

    # The body of a card shows only on the card on top (`group-data-top:grid`, conductor#453), and holds the Card's
    # title only: the Engineer Card shows no description (conductor#485).
    [body] = doc |> LazyHTML.query("#lanes-stack-conductor-430 > div") |> Enum.to_list()
    assert "hidden" in classes(body) and "group-data-top:grid" in classes(body)
    assert body |> LazyHTML.query("h3") |> LazyHTML.text() =~ "Card 430"
    refute LazyHTML.text(body) =~ "The Owner can test a Card."

    # A card behind the top one shows only its strip: its body, with the title heading and the description, stays
    # hidden, and its strip holds its number, its time and its status, but no title, no heading and no description.
    for n <- ~w(431 432) do
      article = "#lanes-stack-conductor-#{n}"
      assert doc |> LazyHTML.query("#{article}[data-top]") |> Enum.empty?()
      [behind] = doc |> LazyHTML.query("#{article} > div") |> Enum.to_list()
      assert "hidden" in classes(behind) and "group-data-top:grid" in classes(behind)
      [strip] = doc |> LazyHTML.query("#{article} > button") |> Enum.to_list()
      assert strip |> LazyHTML.query("h3, p") |> Enum.empty?()
      refute LazyHTML.text(strip) =~ "The Owner can test a Card."
      refute LazyHTML.text(strip) =~ "Card #{n}"
      [_number, title, _time, _pill] = children(strip)
      assert LazyHTML.text(title) |> String.trim() == ""
    end

    # The top card's strip shows no title either: its title is the heading of its body.
    [top_strip] = doc |> LazyHTML.query("#lanes-stack-conductor-430 > button") |> Enum.to_list()
    refute LazyHTML.text(top_strip) =~ "Card 430"
    :ok
  end

  # Scenario: A click brings a Lane card to the top with its graph

  defgiven ~r/^the Lane cards of conductor#430 and conductor#431 are stacked, conductor#430 on top\z/,
           _,
           %{conn: conn} do
    run(["conductor#430", "conductor#431"])
    {:ok, view, _html} = live(conn, "/progress")
    _html = loaded(view)
    assert view |> render() |> LazyHTML.from_fragment() |> top() == "lanes-stack-conductor-430"
    {:ok, %{view: view}}
  end

  defwhen ~r/^the Owner clicks the header strip of conductor#431\z/, _, %{view: view} do
    view |> element("#lanes-stack-conductor-431 > button") |> render_click()
    {:ok, %{doc: LazyHTML.from_fragment(render(view))}}
  end

  defthen ~r/^the Lane card of conductor#431 is on top and shows its details\z/, _, %{doc: doc} do
    assert top(doc) == "lanes-stack-conductor-431"
    assert doc |> LazyHTML.query("#lanes-stack-conductor-431 h3") |> LazyHTML.text() =~ "Card 431"
    :ok
  end

  defthen ~r/^the tray links to the drawer of "Release 2", whose graph outlines conductor#431\z/,
          _,
          %{doc: doc} do
    [link] = doc |> LazyHTML.query("[data-tray] a[data-milestone-link]") |> Enum.to_list()
    assert LazyHTML.attribute(link, "href") == ["#milestone-1"]
    assert LazyHTML.text(link) =~ "Milestone 1: Release 2"

    for drawing <- Enum.to_list(LazyHTML.query(drawer(doc), "[data-columns]")) do
      assert drawing |> LazyHTML.query("[data-picked]") |> LazyHTML.attribute("data-graph-node") ==
               ["conductor#431"]
    end

    :ok
  end

  # Scenario: No open Card

  defgiven ~r/^every Card of the milestone "Release 2" is closed\z/, _, _ do
    record(%{}, 7)
    :ok
  end

  defthen ~r/^the page shows the empty state of the approved design\z/, _, %{view: view} do
    doc = LazyHTML.from_fragment(render(view))

    # The empty state of the Engineers panel of the design (the story `engineers_panel` in its state `empty`).
    assert doc |> LazyHTML.query("#lanes") |> LazyHTML.text() =~ "No cards in development"
    assert doc |> LazyHTML.query("#lanes article") |> Enum.count() == 0
    assert doc |> LazyHTML.query("[data-tray]") |> Enum.count() == 0
    # No panel of the old design draws the milestone apart from the tray.
    assert doc |> LazyHTML.query("#roadmap") |> Enum.count() == 0
    :ok
  end

  # The Dependencies Fact of the milestone "Release 2": `open`, each open Card with the Cards it waits on, and `closed`
  # closed Cards.
  defp record(open, closed) do
    cards =
      Map.new(open, fn {card, blockers} ->
        {card, %{title: "Card #{number(card)}", blockers: blockers}}
      end)

    milestone = %{
      id: 9,
      title: "Release 2",
      description: "",
      state: "open",
      url: @milestone_url,
      open: map_size(cards),
      closed: closed
    }

    # The GitHost Sensor gives each open Card of the milestone to the tray too, with the key of its milestone
    # (conductor#465).
    own = "Release 2"

    :ok =
      StateKeeper.update(%Dependencies{
        cards: cards,
        milestone: milestone,
        board: Map.new(cards, fn {card, entry} -> {card, Map.put(entry, :milestone, own)} end),
        milestones: %{own => milestone},
        # Every Card of the milestone for its drawer (conductor#485): the open ones and the closed ones.
        members: %{
          own =>
            Map.new(cards, fn {card, entry} -> {card, Map.put(entry, :open, true)} end)
            |> Map.merge(
              Map.new(
                1..closed//1,
                &{"conductor##{420 + &1}",
                 %{title: "Card #{420 + &1}", open: false, blockers: []}}
              )
            )
        }
      })
  end

  # The Dependencies Fact of the Background, then an Engineer runs on each of `cards`, and each of `stopped` waits on
  # CI; then one Poller pass at 5 minutes.
  defp run(cards, opts \\ []) do
    record(@open, 2)
    pass(DateTime.add(@t0, -60))

    for card <- cards do
      drag_into_build(card)

      if card in Keyword.get(opts, :stopped, []) do
        Fake.open_pull_request(card, "commit-#{number(card)}")
        Fake.set_ci(card, "pending")
        reconcile()
        HookPass.send(card, "Stop", @t0, %{"last_assistant_message" => "Pushed. CI runs."})
      else
        HookPass.send(card, "UserPromptSubmit", @t0, %{"prompt" => "Go on."})
      end
    end

    pass(DateTime.add(@t0, 5 * 60))
  end

  # The drawer of "Release 2" draws `picked` with the Cards it waits on and the Cards that wait on it, in each drawing.
  defp assert_drawer(doc, picked, waits_on: waits_on, waited_by: waited_by) do
    for drawing <- Enum.to_list(LazyHTML.query(drawer(doc), "[data-columns]")) do
      edges = edges(drawing)
      assert for({from, ^picked} <- edges, do: from) == waits_on
      assert for({^picked, to} <- edges, to != "milestone", do: to) == waited_by
      assert picked(drawing) == [picked]
    end
  end

  defp edges(drawing),
    do:
      for(
        edge <- Enum.to_list(LazyHTML.query(drawing, "[data-graph-edge]")),
        do: {hd(LazyHTML.attribute(edge, "data-from")), hd(LazyHTML.attribute(edge, "data-to"))}
      )

  defp picked(drawing),
    do: drawing |> LazyHTML.query("[data-picked]") |> LazyHTML.attribute("data-graph-node")

  defp drawer(doc) do
    drawer = LazyHTML.query(doc, "#milestone-1")
    assert [_one] = Enum.to_list(drawer), "the page draws the drawer of Release 2"
    drawer
  end

  # The straight runs of an SVG path of M, L and Q commands: from each point where the path goes straight to the next.
  defp runs(d) do
    d
    |> String.split(~r/(?=[MLQ])/, trim: true)
    |> Enum.map(&command/1)
    |> Enum.reduce({nil, []}, fn
      {"M", [p]}, {_last, runs} -> {p, runs}
      {"L", [p]}, {last, runs} -> {p, [[last, p] | runs]}
      {"Q", [_control, p]}, {_last, runs} -> {p, runs}
    end)
    |> elem(1)
  end

  # One command of a path: its letter and its points.
  defp command(text) do
    numbers = for [n] <- Regex.scan(~r/-?\d+(?:\.\d+)?/, text), do: number_of(n)
    {String.first(text), numbers |> Enum.chunk_every(2) |> Enum.map(fn [x, y] -> {x, y} end)}
  end

  defp number_of(text), do: String.to_float(if(text =~ ".", do: text, else: text <> ".0"))

  defp tray(doc), do: LazyHTML.query(doc, "[data-tray]")

  defp top(doc),
    do:
      doc
      |> LazyHTML.query("#lanes-stack > article[data-top]")
      |> LazyHTML.attribute("id")
      |> List.first()

  defp pill(article),
    do:
      article |> LazyHTML.query("button > span.rounded-field") |> LazyHTML.text() |> String.trim()

  defp children(node) do
    node |> LazyHTML.child_nodes() |> Enum.filter(&(LazyHTML.tag(&1) != []))
  end

  defp classes(node), do: node |> LazyHTML.attribute("class") |> List.first("") |> String.split()

  defp number(card), do: card |> String.split("#") |> List.last()

  # One Poller pass at `now`, then each Command it picked.
  defp pass(now) do
    StopsPass.run(now)
    Oban.drain_queue(queue: :default)
    :ok
  end
end
