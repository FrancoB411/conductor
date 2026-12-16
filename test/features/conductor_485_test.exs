defmodule Conductor.Features.Conductor485Test do
  # dendral/conductor#485: the Milestones panel of the Progress page shows each open milestone in priority order, each
  # in a closed drawer that holds the dependency graph of all its Cards, and the Engineer Card links to the drawer of
  # its milestone. The scenarios record a Dependencies Fact as the GitHost Sensor writes it, run an Engineer through the
  # board reconcile and its hooks, as the test of conductor#427 does, and open the page through the real Endpoint
  # (Phoenix.LiveViewTest). The phone scenario saves the page with the app's stylesheet and opens it at 390 px in the
  # pinned browser (test/visual/drawer_fits.mjs). The Storybook scenario opens the story pages as the Storybook draws
  # them in the test env.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper, the test GitHost and the test Engineer are named processes.
  use Cabbage.Feature, async: false, file: "conductor-485.feature"

  import Conductor.BoardActions, only: [drag_into_build: 1]
  import ConductorWeb.MilestonePaths
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.BoardActions
  alias Conductor.Core.Facts.Dependencies
  alias Conductor.DesignValues
  alias Conductor.Inputs.HookPass
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.StateKeeper
  alias ConductorWeb.ProgressPages

  @endpoint ConductorWeb.Endpoint

  # Mon 2026-12-07, 10:00 AM EST.
  @t0 ~U[2026-12-07 15:00:00Z]

  @visual Path.expand("../visual", __DIR__)

  # Three open milestones, the oldest first. A Card of the second (conductor#21) waits on a Card of the third
  # (conductor#30), so the third comes before the second. The second holds Cards of two repos, and conductor#20 holds
  # up two Cards.
  @first "Franco runs the whole platform from one dendral binary"
  @second "Each repo holds one concern"
  @third "Conductor shows the true state of every Card and every change"

  @milestones [
    {7, @first,
     %{
       "conductor#10" => {true, []},
       "conductor#11" => {false, []}
     }},
    {8, @second,
     %{
       "conductor#20" => {true, []},
       "conductor#21" => {true, ["conductor#30"]},
       "conductor#22" => {true, ["conductor#20"]},
       "conductor#23" => {true, ["conductor#20"]},
       "Dendral-Platform#5" => {false, []}
     }},
    {12, @third,
     %{
       "conductor#30" => {true, []},
       "conductor#31" => {true, ["conductor#30"]}
     }}
  ]

  # A milestone of 8 Cards in one layer: each waits on conductor#40.
  @wide "Each Card fits a phone"

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    :ok = Supervisor.terminate_child(Conductor.WorkSupervisor, StateKeeper)
    {:ok, _pid} = Supervisor.restart_child(Conductor.WorkSupervisor, StateKeeper)
    {:ok, _board} = BoardActions.start_board()
    [conn: build_conn()]
  end

  # Scenario: The Owner sees the milestones in priority order

  defgiven ~r/^three milestones, and a Card of the second milestone waits on a Card of the third\z/,
           _,
           _ do
    record(@milestones)
    {:ok, %{}}
  end

  defwhen ~r/^the Owner opens the Progress page\z/, _, %{conn: conn} do
    {:ok, view, _html} = live(conn, "/progress")
    {:ok, %{view: view, doc: LazyHTML.from_fragment(render(view))}}
  end

  defthen ~r/^the Milestones panel shows the third milestone before the second, each drawer closed\z/,
          _,
          %{doc: doc} do
    assert names(doc) == [@first, @third, @second]
    drawers = doc |> LazyHTML.query("#milestones details") |> Enum.to_list()
    assert length(drawers) == 3

    for drawer <- drawers,
        do: assert(LazyHTML.attribute(drawer, "open") == [], "each drawer is closed")

    assert doc |> LazyHTML.query("#milestones header") |> LazyHTML.text() =~ "in priority order"
    :ok
  end

  defthen ~r/^each row shows its order number, its full name, its bar and its done\/total count\z/,
          _,
          %{doc: doc} do
    rows =
      for summary <- doc |> LazyHTML.query("#milestones summary") |> Enum.to_list() do
        {text(summary, "[data-place]"), text(summary, "[data-name]"),
         summary |> LazyHTML.query("svg[data-milestone-bar]") |> Enum.count(),
         text(summary, "[data-count]")}
      end

    assert rows == [
             {"1.", @first, 1, "1/2"},
             {"2.", @third, 1, "0/2"},
             {"3.", @second, 1, "1/5"}
           ]

    :ok
  end

  # Scenario: The Owner opens a milestone and sees its hotspot

  defgiven ~r/^a milestone whose Card waits on a Card of another milestone, and a Card that two Cards wait on\z/,
           _,
           _ do
    record(@milestones)
    {:ok, %{}}
  end

  defwhen ~r/^the Owner opens the drawer of that milestone\z/, _, %{conn: conn} do
    {:ok, view, _html} = live(conn, "/progress")
    doc = LazyHTML.from_fragment(render(view))
    # The drawer opens in the browser; its graph is in the page, closed or open.
    [drawer] = doc |> LazyHTML.query("#milestone-3") |> Enum.to_list()
    assert text(drawer, "summary [data-name]") == @second

    # The page's policy (`default-src 'self'`) drops each inline style, so SVG attributes place each part of the graph
    # (ui-and-operations.md, "A page loads only files that Conductor serves").
    assert doc |> LazyHTML.query("#milestones [style], #milestones style") |> Enum.empty?()
    {:ok, %{drawer: drawer}}
  end

  defthen ~r/^the graph shows every Card of the milestone from every repo, and ends in one milestone node\z/,
          _,
          %{drawer: drawer} do
    for drawing <- drawings(drawer) do
      nodes =
        drawing |> LazyHTML.query("[data-graph-node]") |> LazyHTML.attribute("data-graph-node")

      assert Enum.sort(nodes) ==
               Enum.sort([
                 "conductor#20",
                 "conductor#21",
                 "conductor#22",
                 "conductor#23",
                 "Dendral-Platform#5",
                 "conductor#30"
               ])

      assert drawing |> LazyHTML.query("[data-milestone-node]") |> Enum.count() == 1
      assert drawing |> LazyHTML.query("[data-arrow-head=milestone]") |> Enum.count() == 1

      edges =
        for edge <- Enum.to_list(LazyHTML.query(drawing, "[data-graph-edge]")),
            do:
              {hd(LazyHTML.attribute(edge, "data-from")),
               to(hd(LazyHTML.attribute(edge, "data-to")))}

      assert_ends_in_milestone(%{nodes: Map.new(nodes, &{&1, %{}}), edges: edges})
    end

    :ok
  end

  defthen ~r/^the Card of the other milestone has a dashed border and the label "Milestone N"\z/,
          _,
          %{drawer: drawer} do
    for drawing <- drawings(drawer) do
      [card] =
        drawing |> LazyHTML.query(~s([data-graph-node="conductor#30"] > div)) |> Enum.to_list()

      assert "border-dashed" in classes(card)
      assert text(card, "[data-other-milestone]") == "Milestone 2"
    end

    :ok
  end

  defthen ~r/^the Card that two Cards wait on says "2 Cards wait on it"\z/, _, %{drawer: drawer} do
    for drawing <- drawings(drawer) do
      assert text(drawing, ~s([data-graph-node="conductor#20"] [data-why])) ==
               "2 Cards wait on it"

      assert drawing |> LazyHTML.query("[data-why]") |> Enum.count() == 1
    end

    :ok
  end

  # Scenario: The Owner goes from an Engineer Card to its milestone

  defgiven ~r/^an Engineer works on a Card of milestone 2\z/, _, %{conn: conn} do
    record(@milestones)
    run(["conductor#30"])
    {:ok, view, _html} = live(conn, "/progress")
    {:ok, %{view: view}}
  end

  defwhen ~r/^the Owner presses the link "Milestone 2: <name> ›" under the Engineer Card\z/,
          _,
          %{view: view} do
    link = element(view, "[data-tray] a[data-milestone-link]")
    assert render(link) =~ "Milestone 2: #{@third}"

    [a] =
      view
      |> render()
      |> LazyHTML.from_fragment()
      |> LazyHTML.query("[data-tray] a[data-milestone-link]")
      |> Enum.to_list()

    render_click(link)
    {:ok, %{link: a, doc: LazyHTML.from_fragment(render(view))}}
  end

  defthen ~r/^the page scrolls to the drawer of milestone 2, opens it, and outlines that Card as picked\z/,
          _,
          %{link: link, doc: doc} do
    # The link is an anchor of the drawer, so the browser scrolls to it, and its press opens the drawer.
    assert LazyHTML.attribute(link, "href") == ["#milestone-2"]
    [click] = LazyHTML.attribute(link, "phx-click")
    assert ["set_attr", %{"attr" => ["open", ""], "to" => "#milestone-2"}] in Jason.decode!(click)

    # The drawer keeps the state that the browser gives it when the page draws again.
    [mounted] = doc |> LazyHTML.query("#milestone-2") |> LazyHTML.attribute("phx-mounted")
    assert [["ignore_attrs", %{"attrs" => ["open"]}]] = Jason.decode!(mounted)

    [drawer] = doc |> LazyHTML.query("#milestone-2") |> Enum.to_list()

    for drawing <- drawings(drawer) do
      assert drawing |> LazyHTML.query("[data-picked]") |> LazyHTML.attribute("data-graph-node") ==
               ["conductor#30"]
    end

    :ok
  end

  # Scenario: The Owner reads a graph on a phone (tagged e2e: a real browser draws the page at 390 px)

  defgiven ~r/^a milestone with 8 Cards in one layer\z/, _, _ do
    record([
      {20, @wide,
       Map.new(41..48, &{"conductor##{&1}", {true, ["conductor#40"]}})
       |> Map.put("conductor#40", {true, []})}
    ])

    {:ok, %{}}
  end

  defwhen ~r/^the Owner opens its drawer at 390 px wide\z/, _, %{conn: conn} do
    {:ok, view, _html} = live(conn, "/progress")
    Mix.Task.rerun("tailwind", ["conductor"])
    file = ProgressPages.save_page("progress-485.html", render(view))

    {output, status} =
      System.cmd("node", ["drawer_fits.mjs", file, "#milestone-1"],
        cd: @visual,
        stderr_to_stdout: true
      )

    assert status == 0, output
    {:ok, %{fits: output |> String.split("\n", trim: true) |> List.last() |> Jason.decode!()}}
  end

  defthen ~r/^each Card fills one row, the page does not scroll sideways, and the drawer has no inner scroll box\z/,
          _,
          %{fits: fits} do
    cards = fits["cards"]
    assert length(cards) == 9

    # One Card in each row: no two Cards share a row, and each takes the width of the drawing but for its two margins,
    # where the lines run: 300 of the 352 px of the phone drawing (ConductorWeb.MilestoneLayout).
    tops = Enum.map(cards, & &1["top"])
    assert length(Enum.uniq(tops)) == 9

    for card <- cards,
        do: assert(card["width"] >= fits["drawer"]["width"] * 300 / 352 - 1, inspect(card))

    assert fits["scrollWidth"] <= fits["width"], "the page scrolls sideways: #{inspect(fits)}"
    assert fits["scrollers"] == [], "an element of the drawer scrolls inside it"
    :ok
  end

  # Scenario: The Owner reviews each part in the Storybook

  defgiven ~r/^the new and the changed parts of the page\z/, _, _ do
    parts =
      for row <- DesignValues.lane_components(),
          name = Path.basename(row.story, ".story.exs"),
          name in ~w(milestones_panel milestone_drawer milestone_graph milestone_bar graph_card lane_stack dependency_tray engineers_panel),
          do: {name, row.states}

    assert length(parts) == 8, "test/visual/designs/README.md names each part of the Card"
    {:ok, %{parts: parts}}
  end

  defwhen ~r/^the Owner opens their story pages\z/, _, %{parts: parts} do
    pages =
      for {name, states} <- parts do
        assert get("/storybook/screen/#{name}").status == 200, "the Storybook shows #{name}"

        {name,
         for(
           state <- states,
           do: {state, get("/storybook/iframe/screen/#{name}?variation_id=#{state}")}
         )}
      end

    {:ok, %{pages: pages}}
  end

  defthen ~r/^each part shows each data case and each state that this Card names\z/, _, %{
    pages: pages
  } do
    named = %{
      "milestones_panel" => ~w(empty few picked),
      "milestone_drawer" => ~w(closed open no_cards one_card all_done none_done long_name),
      "milestone_graph" => ~w(hotspot other_milestone no_milestone two_repos wide picked),
      "milestone_bar" => ~w(empty part all_done),
      "graph_card" => ~w(working ci draft done picked hotspot other_milestone no_milestone),
      "lane_stack" => ~w(trimmed long_title other_repo),
      "dependency_tray" => ~w(milestone_link no_milestone)
    }

    for {name, states} <- pages do
      for state <- Map.get(named, name, []),
          do: assert(List.keymember?(states, state, 0), "#{name} names the state #{state}")

      for {state, conn} <- states do
        assert conn.status == 200, "the Storybook draws #{name} in the state #{state}"
        doc = LazyHTML.from_document(conn.resp_body)

        assert doc |> LazyHTML.query("[data-phx-main] *") |> Enum.count() > 0,
               "#{name} #{state} draws its part"
      end
    end

    :ok
  end

  # The Dependencies Fact of `milestones`, each `{id, title, cards}`, with each Card `{open, blockers}`. Each open Card
  # is on the Board in Draft, with the key of its milestone.
  defp record(milestones) do
    members = Map.new(milestones, fn {_id, title, cards} -> {title, members(cards)} end)
    counts = Map.new(milestones, fn {id, title, cards} -> {title, count(id, title, cards)} end)
    roadmap = counts[milestones |> hd() |> elem(1)]

    fact = %Dependencies{
      cards: %{},
      milestone: roadmap,
      board: board(members),
      milestones: counts
    }

    :ok = StateKeeper.update(%{fact | members: members, other_blockers: other_blockers(members)})
  end

  defp members(cards),
    do:
      Map.new(cards, fn {card, {open, blockers}} ->
        {card, %{title: "Card #{card}", open: open, blockers: blockers}}
      end)

  defp count(id, title, cards) do
    closed = Enum.count(cards, fn {_card, {open, _}} -> not open end)

    %{
      id: id,
      title: title,
      description: "",
      state: "open",
      url: "https://git.example.org/dendral/conductor/milestone/#{id}",
      open: map_size(cards) - closed,
      closed: closed
    }
  end

  # Each Card outside a milestone that one of its Cards waits on, with the title of its own milestone.
  defp other_blockers(members) do
    owner = for {title, held} <- members, {card, _} <- held, into: %{}, do: {card, title}

    for {_title, held} <- members,
        {_card, %{blockers: on}} <- held,
        blocker <- on,
        not Map.has_key?(held, blocker),
        into: %{},
        do: {blocker, %{title: "Card #{blocker}", milestone: owner[blocker]}}
  end

  # The open Cards on the Board, each with the key of its milestone; the test GitHost holds each one of conductor.
  defp board(members) do
    board =
      for {title, held} <- members,
          {card, %{open: true} = entry} <- held,
          into: %{},
          do: {card, %{title: entry.title, milestone: title, blockers: entry.blockers}}

    for card <- Map.keys(board), String.starts_with?(card, "conductor#"), do: Fake.add_card(card)
    board
  end

  # An Engineer runs on each of `cards`, with one Poller pass after it starts.
  defp run(cards) do
    pass(DateTime.add(@t0, -60))

    for card <- cards do
      drag_into_build(card)
      HookPass.send(card, "UserPromptSubmit", @t0, %{"prompt" => "Go on."})
    end

    pass(DateTime.add(@t0, 5 * 60))
  end

  defp pass(now) do
    StopsPass.run(now)
    Oban.drain_queue(queue: :default)
    :ok
  end

  # The four drawings of the graph of a drawer: one for each number of Cards in a row, as the container query picks one.
  defp drawings(drawer) do
    drawings = drawer |> LazyHTML.query("[data-columns]") |> Enum.to_list()
    assert length(drawings) == 4
    drawings
  end

  defp names(doc),
    do:
      doc
      |> LazyHTML.query("#milestones summary [data-name]")
      |> Enum.map(&String.trim(LazyHTML.text(&1)))

  defp text(node, selector),
    do: node |> LazyHTML.query(selector) |> LazyHTML.text() |> String.trim()

  defp to("milestone"), do: :milestone
  defp to(card), do: card

  defp classes(node), do: node |> LazyHTML.attribute("class") |> List.first("") |> String.split()

  defp get(path), do: dispatch(build_conn(), @endpoint, :get, path)
end
