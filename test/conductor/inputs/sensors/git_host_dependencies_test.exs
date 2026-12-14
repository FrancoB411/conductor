defmodule Conductor.Inputs.Sensors.GitHostDependenciesTest do
  @moduledoc """
  The read of the dependencies of the GitHost Sensor (`Sensors.GitHost.read_dependencies/0`, conductor#465) reads the
  open Cards on the Board in any repo of the organization, each with its own milestone and the Cards it waits on, and
  the dependency tray of the Progress page (`ConductorWeb.ProgressRows.tray/2`) shows each Card's own milestone and
  its links in both directions.

  It keeps the rule "Each Sensor read is bounded" (guides/architecture/loop-and-state.md, section 3): for N open Cards
  on the Board, one read makes at most N dependency reads and one read for each milestone in use. The Fake GitHost
  counts each read.
  """

  # Not async: the StateKeeper and the test GitHost are named processes, and the test names the roadmap milestone in
  # the app's config.
  use ExUnit.Case, async: false

  import Phoenix.LiveViewTest, only: [render_component: 2]

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.Inputs.Sensors.GitHost, as: GitHostSensor
  alias Conductor.Runtime.StateKeeper
  alias ConductorWeb.LaneComponents
  alias ConductorWeb.ProgressRows

  @now ~U[2026-12-14 15:00:00Z]

  # Two repos, two milestones, and a Card in none. Each Card with the Cards it waits on, its column and its milestone
  # id (each id is a milestone of the Card's repo).
  @board %{
    "Dendral-Platform#802" => {[], "Build", 12},
    "Dendral-Platform#804" => {["Dendral-Platform#802"], "Draft", 12},
    "Dendral-Platform#805" => {["Dendral-Platform#802", "conductor#470"], "Draft", 12},
    "conductor#470" => {[], "Review", 20},
    "conductor#471" => {["Dendral-Platform#802"], "Draft", nil}
  }

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    :ok = Supervisor.terminate_child(Conductor.WorkSupervisor, StateKeeper)
    {:ok, _pid} = Supervisor.restart_child(Conductor.WorkSupervisor, StateKeeper)
    start_supervised!(Fake)

    saved = Application.get_env(:conductor, :roadmap)

    Application.put_env(:conductor, :roadmap,
      repo: "conductor",
      milestone: "Release 2",
      branch: "roadmap-graph",
      path: "ROADMAP-GRAPH.md"
    )

    on_exit(fn -> Application.put_env(:conductor, :roadmap, saved) end)

    for {card, {blockers, column, _id}} <- @board do
      Fake.add_card(card)
      if column != "Draft", do: Fake.move(card, column)
      for blocker <- blockers, do: Fake.link_blocker(card, blocker)
    end

    Fake.add_milestone("Dendral-Platform", 12, "", [
      "Dendral-Platform#802",
      "Dendral-Platform#804",
      "Dendral-Platform#805"
    ])

    Fake.name_milestone("Dendral-Platform", 12, "Franco reaches everything from anywhere")
    Fake.add_milestone("conductor", 20, "", ["conductor#470"])
    Fake.name_milestone("conductor", 20, "Release 2")

    # A Card in Done and a closed Card are finished: the Sensor reads neither.
    Fake.add_card("conductor#460")
    Fake.move("conductor#460", "Done")
    Fake.add_card("conductor#461")
    Fake.close("conductor#461")
    :ok
  end

  test "for N open Cards on the Board, one read makes at most N dependency reads and one read per milestone" do
    :ok = GitHostSensor.read_dependencies()

    assert Fake.reads(:blockers) <= map_size(@board)

    # The two milestones of the Board's Cards: "Release 2", the roadmap milestone, holds conductor#470, which is on the
    # Board too, and the Sensor reads both the Card and the milestone once.
    assert Fake.reads(:milestone) <= 2

    # The next read reads as much again: the bound holds on each run, and nothing grows.
    :ok = GitHostSensor.read_dependencies()
    assert Fake.reads(:blockers) <= 2 * map_size(@board)
    assert Fake.reads(:milestone) <= 4
  end

  test "each Card's tray holds its own milestone and its links in both directions, across repos" do
    data = read_and_show(Map.keys(@board))

    # Dendral-Platform#802: its own milestone, and the three Cards that wait on it, of both repos.
    tray = ProgressRows.tray(data, "Dendral-Platform#802")
    assert tray.milestone.name == "Franco reaches everything from anywhere"
    assert {tray.milestone.closed, tray.milestone.total} == {0, 3}

    assert tray.edges == [
             {"Dendral-Platform#802", "Dendral-Platform#804"},
             {"Dendral-Platform#802", "Dendral-Platform#805"},
             {"Dendral-Platform#802", "conductor#471"}
           ]

    # The tray holds Cards of two repos, so each Card shows its repo.
    assert tray.picked.number == "Dendral-Platform#802"
    assert tray.cards["conductor#471"].number == "conductor#471"

    # Dendral-Platform#805 waits on a Card of another repo and another milestone, which names its milestone.
    tray = ProgressRows.tray(data, "Dendral-Platform#805")
    assert tray.milestone.name == "Franco reaches everything from anywhere"

    assert tray.edges == [
             {"Dendral-Platform#802", "Dendral-Platform#805"},
             {"conductor#470", "Dendral-Platform#805"}
           ]

    assert tray.cards["conductor#470"].other == "Release 2"
    assert tray.cards["Dendral-Platform#802"].other == nil

    # conductor#470: the milestone of its own repo, and the Card of the other repo that waits on it.
    tray = ProgressRows.tray(data, "conductor#470")
    assert tray.milestone.name == "Release 2"
    assert tray.edges == [{"conductor#470", "Dendral-Platform#805"}]
  end

  test "a Card with no milestone shows its links and no milestone bar" do
    data = read_and_show(Map.keys(@board))
    tray = ProgressRows.tray(data, "conductor#471")

    assert tray.milestone == nil
    assert tray.edges == [{"Dendral-Platform#802", "conductor#471"}]
    assert tray.drafts == %{ready: [], waiting: []}

    html = render_component(&LaneComponents.dependency_tray/1, tray)
    doc = LazyHTML.from_fragment(html)
    assert doc |> LazyHTML.query("[data-milestone-bar]") |> Enum.empty?()
    assert doc |> LazyHTML.query("[data-milestone-link]") |> Enum.empty?()

    assert doc |> LazyHTML.query("[data-graph=waits-on] span.font-mono") |> LazyHTML.text() =~
             "#802"
  end

  # The Sensor reads the Fake GitHost, and the Progress page shows a Lane for each of `cards`.
  defp read_and_show(cards) do
    :ok = GitHostSensor.read_dependencies()
    {:ok, roadmap} = StateKeeper.roadmap()

    ProgressRows.of(%{
      now: @now,
      lanes: Enum.map(cards, &lane/1),
      owner: [],
      tech_lead: [],
      roadmap: roadmap,
      days: [],
      weeks: []
    })
  end

  defp lane(card),
    do: %{
      card: card,
      title: card,
      cause: nil,
      words: "working",
      delayed?: false,
      since: @now,
      seconds: 0,
      line: nil,
      pill: {"Working", :moving},
      total: 0,
      eta: nil,
      summary: nil,
      pr: nil
    }
end
