defmodule Conductor.Features.Conductor487Test do
  # dendral/conductor#487: the Progress page drops the Burn-down tray. The Milestones panel of conductor#485 shows the
  # progress of each milestone, so the page, the StateKeeper and the roadmap graph keep no daily count of one milestone.
  # The first scenario records a Dependencies Fact as the GitHost Sensor writes it and opens the page through the real
  # Endpoint (Phoenix.LiveViewTest). The second runs one Poller pass at the first time of a new day in the Owner's zone,
  # as the tests of conductor#182 and conductor#417 do, and compares the rows of each table before and after it. The
  # third draws the graph through `Conductor.Core.Roadmap.redraw/1`, as the redraw Command does.
  # The old table of the daily count stays until the Contract Card conductor#488 drops it: the old copy reads it during
  # a Deploy (guides/architecture/changing-code.md, "When Conductor Needs Two Cards").
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper and the test GitHost are named processes.
  use Cabbage.Feature, async: false, file: "conductor-487.feature"

  import Phoenix.ConnTest
  import Phoenix.LiveViewTest
  import ConductorWeb.DisplayLoads, only: [loaded: 1]

  alias Conductor.BoardActions
  alias Conductor.Core.Facts.Dependencies
  alias Conductor.Core.Roadmap
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.Storage.Repo

  @endpoint ConductorWeb.Endpoint

  # Thu 2026-12-10, 00:25 AM EST: the first minutes of a new day in the Owner's zone, and not of a new UTC day.
  @new_day ~U[2026-12-10 05:25:00Z]

  # The StateKeeper keeps no day in memory any more, so each scenario takes it as an earlier test left it.
  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    {:ok, _board} = BoardActions.start_board()
    [conn: build_conn()]
  end

  # Scenario: The Owner opens the Progress page

  defgiven ~r/^two open milestones with Cards, some closed\z/, _, _ do
    record([
      {7, "Show Conductor's true state", ["conductor#1"], ["conductor#2"]},
      {8, "Each repo holds one concern", ["conductor#3", "conductor#4"], []}
    ])

    {:ok, %{}}
  end

  defwhen ~r/^the Owner opens \/progress\z/, _, %{conn: conn} do
    pass(@new_day)
    {:ok, view, _html} = live(conn, "/progress")
    _html = loaded(view)
    {:ok, %{view: view}}
  end

  defthen ~r/^the page shows the Owner's to-do list, the TechLead's to-do list, the Engineers panel, the Milestones panel and the Performance measures\z/,
          _,
          %{view: view} do
    for panel <- ~w(owner-to-do tech-lead-to-do lanes milestones performance),
        do: assert(has_element?(view, "##{panel}"), "the page shows ##{panel}")

    assert has_element?(view, "#milestones [data-count]", "1/2")
    :ok
  end

  defthen ~r/^the page shows no Burn-down tray and no row of a day\z/, _, %{view: view} do
    # The page holds the five panels of the Scenario, and the Shipped panel of conductor#499, and no other panel, so it
    # holds no tray of a daily count.
    panels = view |> render() |> LazyHTML.from_fragment() |> LazyHTML.query("section[id]")

    assert LazyHTML.attribute(panels, "id") ==
             ~w(owner-to-do tech-lead-to-do lanes milestones shipped performance)

    refute has_element?(view, "[data-col=day]")
    :ok
  end

  # Scenario: A new day comes

  defgiven ~r/^a Dependencies Fact and a Clock Fact of a new day in the Owner's time zone\z/,
           _,
           _ do
    record([{7, "Show Conductor's true state", ["conductor#1"], ["conductor#2"]}])
    {:ok, %{before: rows()}}
  end

  defwhen ~r/^the StateKeeper takes the Clock Fact\z/, _, _ do
    pass(@new_day)

    # A later Clock Fact of the same day: the StateKeeper takes it after the first, so the first one's writes ended.
    pass(DateTime.add(@new_day, 60))
    {:ok, %{}}
  end

  # The Clock Fact writes no row of a daily count: no table holds more rows, but two. `oban_jobs` holds the jobs that
  # the pass queued and ran. `refactor_lists` holds the TechLead's refactor list of the week before, which the first
  # Clock Fact of a fresh StateKeeper saves once a week (`StateKeeper.ScoreRecorder`).
  defthen ~r/^the StateKeeper writes no row of a daily count\z/, _, %{before: before} do
    grown = for {table, count} <- rows(), count > Map.get(before, table, 0), do: table
    assert grown -- ["oban_jobs", "refactor_lists"] == []
    :ok
  end

  # Scenario: Conductor redraws the roadmap graph

  defgiven ~r/^the milestone holds 45 Cards, 37 closed\z/, _, _ do
    cards =
      Map.new(1..8, fn n ->
        blockers = if n > 1, do: ["conductor##{n - 1}"], else: []
        {"conductor##{n}", %{title: "Card #{n}", blockers: blockers}}
      end)

    {:ok,
     %{
       dependencies: %Dependencies{
         cards: cards,
         commit: "c1",
         milestone: %{title: "Show Conductor's true state", open: 8, closed: 37}
       }
     }}
  end

  defwhen ~r/^Conductor redraws ROADMAP-GRAPH.md\z/, _, %{dependencies: dependencies} do
    {text, _fingerprint} = Roadmap.redraw(dependencies)
    {:ok, %{text: text}}
  end

  defthen ~r/^the file starts with the comment "Conductor draws this file", not with a count line\z/,
          _,
          %{text: text} do
    assert text =~ ~r/\A<!-- Conductor draws this file /
    refute text =~ "37 of 45 closed"
    refute text =~ "8 open."
    :ok
  end

  # The Dependencies Fact of `milestones`, as the GitHost Sensor writes it: each `{id, title, open, closed}` gives the
  # members of the milestone, its open Cards and its closed Cards, and their count. The first is the roadmap milestone.
  defp record([{_id, roadmap, _open, _closed} | _] = milestones) do
    counts = Map.new(milestones, &count/1)

    :ok =
      StateKeeper.update(%Dependencies{
        cards: %{},
        milestone: counts[roadmap],
        milestones: counts,
        members: Map.new(milestones, &members/1)
      })
  end

  defp members({_id, title, open, closed}) do
    cards = Enum.map(open, &{&1, true}) ++ Enum.map(closed, &{&1, false})
    {title, Map.new(cards, fn {card, open?} -> {card, member(card, open?)} end)}
  end

  defp count({id, title, open, closed}) do
    url = "https://git.example.org/dendral/conductor/milestone/#{id}"
    link = %{id: id, title: title, description: "", state: "open", url: url}
    {title, Map.merge(link, %{open: length(open), closed: length(closed)})}
  end

  defp member(card, open?), do: %{title: "Card #{card}", open: open?, blockers: []}

  defp pass(now) do
    StopsPass.run(now)
    Oban.drain_queue(queue: :default)
    :ok
  end

  # The count of rows of each table of the SQLite database, but the tables that Ecto and SQLite own.
  defp rows do
    %{rows: tables} =
      Repo.query!(
        "SELECT name FROM sqlite_master WHERE type = 'table' " <>
          "AND name NOT IN ('schema_migrations', 'sqlite_sequence')"
      )

    Map.new(tables, fn [table] ->
      %{rows: [[count]]} = Repo.query!(~s[SELECT count(*) FROM "#{table}"])
      {table, count}
    end)
  end
end
