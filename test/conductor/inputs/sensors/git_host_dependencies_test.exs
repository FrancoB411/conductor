defmodule Conductor.Inputs.Sensors.GitHostDependenciesTest do
  @moduledoc """
  The read of the dependencies of the GitHost Sensor (`Sensors.GitHost.read_dependencies/0`, conductor#465) reads the
  open Cards on the Board in any repo of the organization, each with its own milestone and the Cards it waits on, and
  the dependency tray of the Progress page (`ConductorWeb.ProgressRows.tray/2`) shows each Card's own milestone and
  its links in both directions.

  It keeps the rule "Each Sensor read is bounded" (guides/architecture/loop-and-state.md, section 3): for N open Cards
  on the Board and M more open Cards of the roadmap milestone off the Board, the full read makes N + M dependency reads
  and one read of the roadmap milestone, and a read with no changed Card makes none (conductor#797). The Gitea twin counts each read.
  """

  # Not async: the StateKeeper and the test GitHost are named processes, and the test names the roadmap milestone in
  # the app's config.
  use ExUnit.Case, async: false

  import Phoenix.LiveViewTest, only: [render_component: 2]

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.BoardActions
  alias Conductor.Inputs.Sensors.GitHost, as: GitHostSensor
  alias Conductor.Runtime.StateKeeper
  alias ConductorWeb.LaneComponents
  alias ConductorWeb.ProgressRows
  alias ConductorWeb.TrayRead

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

  # An open Card of the roadmap milestone that the Owner took off the Board: the roadmap graph still reads it.
  @off_board "conductor#472"

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    :ok = Supervisor.terminate_child(Conductor.WorkSupervisor, StateKeeper)
    {:ok, _pid} = Supervisor.restart_child(Conductor.WorkSupervisor, StateKeeper)
    Twin.new_org()
    BoardActions.use_git_host(Gitea)

    saved = Application.get_env(:conductor, :roadmap)

    Application.put_env(:conductor, :roadmap,
      repo: "conductor",
      milestone: "Release 2",
      branch: "roadmap-graph",
      path: "ROADMAP-GRAPH.md"
    )

    on_exit(fn -> Application.put_env(:conductor, :roadmap, saved) end)

    for {card, {blockers, column, _id}} <- @board do
      Twin.put_card(card)
      if column != "Draft", do: Twin.move(card, column)
      for blocker <- blockers, do: Twin.depend(card, blocker)
    end

    Twin.hold_milestone("Dendral-Platform", 12, "Franco reaches everything from anywhere", [
      "Dendral-Platform#802",
      "Dendral-Platform#804",
      "Dendral-Platform#805"
    ])

    # The roadmap milestone "Release 2" holds conductor#470, which is on the Board, and @off_board, which is not.
    Twin.put_card(@off_board)
    Twin.take_off_board(@off_board)
    Twin.hold_milestone("conductor", 20, "Release 2", ["conductor#470", @off_board])

    # A Card in Done and a closed Card are finished: the Sensor reads neither.
    Twin.put_card("conductor#460")
    Twin.move("conductor#460", "Done")
    Twin.put_card("conductor#461")
    Twin.close("conductor#461")
    :ok
  end

  test "for N open Cards on the Board and M more of the roadmap milestone, the full read makes N + M dependency reads, and the next read none" do
    {:ok, requests} = Twin.requests(&GitHostSensor.read_dependencies/0)

    # N = 5 open Cards on the Board, and M = 1 open Card of the roadmap milestone off the Board. conductor#470 is on the
    # Board and in the roadmap milestone: the Sensor reads it once. The Card in Done and the closed Card: never.
    read = for {:dependencies, card} <- requests, do: card
    assert Enum.sort(read) == Enum.sort([@off_board | Map.keys(@board)])

    # One read by name: "Release 2", the roadmap milestone. The milestone of the Dendral-Platform Cards is open, so it
    # comes in the lists of the milestones (conductor#485).
    assert Enum.count(requests, &match?({:milestone, _none}, &1)) == 1

    # No Card changed, so the next read reads no dependency list (conductor#797).
    {:ok, requests} = Twin.requests(&GitHostSensor.read_dependencies/0)
    assert length(requests) <= 3
    refute List.keymember?(requests, :dependencies, 0)
  end

  test "each Card's tray links its own milestone, whose drawer holds its links in both directions, across repos" do
    data = read_and_show(Map.keys(@board))
    own = "Franco reaches everything from anywhere"

    # Dendral-Platform#802: its own milestone, and its drawer holds the Cards that wait on it, of both repos
    # (conductor#485).
    tray = ProgressRows.tray(data, "Dendral-Platform#802")
    assert %{name: ^own, drawer: drawer} = tray.milestone
    row = Enum.find(data.milestones, &(&1.name == own))
    assert row.id == drawer
    assert {row.closed, row.total} == {0, 3}

    assert {"Dendral-Platform#802", "Dendral-Platform#804"} in row.graph.edges
    assert {"Dendral-Platform#802", "Dendral-Platform#805"} in row.graph.edges

    # Dendral-Platform#805 waits on a Card of another repo and another milestone, which names its milestone by its
    # place in the panel.
    assert ProgressRows.tray(data, "Dendral-Platform#805").milestone.name == own
    assert {"conductor#470", "Dendral-Platform#805"} in row.graph.edges
    release = Enum.find(data.milestones, &(&1.name == "Release 2"))
    assert row.graph.nodes["conductor#470"].other == "Milestone #{release.place}"
    assert row.graph.nodes["Dendral-Platform#802"].other == nil

    # The drawer draws the name of the other milestone on that Graph card only, in each drawing.
    doc = LazyHTML.from_fragment(render_component(&LaneComponents.milestone_drawer/1, row: row))

    labels =
      doc
      |> LazyHTML.query("[data-other-milestone]")
      |> Enum.map(&String.trim(LazyHTML.text(&1)))
      |> Enum.uniq()

    assert labels == ["Milestone #{release.place}"]

    # conductor#470: the milestone of its own repo. Its drawer holds its own Cards; the Card of the other repo that
    # waits on it shows in the drawer of that Card's milestone, above.
    assert ProgressRows.tray(data, "conductor#470").milestone.name == "Release 2"
    assert Map.has_key?(release.graph.nodes, "conductor#470")
    refute Map.has_key?(release.graph.nodes, "Dendral-Platform#805")
  end

  test "a Card with no milestone shows an empty tray: no link to a drawer, and no text" do
    data = read_and_show(Map.keys(@board))
    tray = ProgressRows.tray(data, "conductor#471")
    assert tray.milestone == nil

    doc = LazyHTML.from_fragment(render_component(&LaneComponents.dependency_tray/1, tray))
    assert doc |> LazyHTML.query("[data-milestone-link]") |> Enum.empty?()

    assert doc |> LazyHTML.query("[data-tray]") |> LazyHTML.text() |> String.trim() == ""
  end

  # The Sensor reads the Gitea twin, and the Progress page shows a Lane for each of `cards`.
  defp read_and_show(cards) do
    :ok = GitHostSensor.read_dependencies()
    {:ok, roadmap} = StateKeeper.roadmap()
    TrayRead.show(roadmap, cards, @now)
  end
end
