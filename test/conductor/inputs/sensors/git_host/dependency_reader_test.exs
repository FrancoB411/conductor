defmodule Conductor.Inputs.Sensors.GitHost.DependencyReaderTest do
  @moduledoc """
  The unit test of card 483: a milestone holds its Cards from every repo. `DependencyReader.read/0` reads the Fake
  GitHost, where three repos each hold a milestone of one title, and the test reads the `Dependencies` Fact that it
  gives, with no StateKeeper and no tray.

  Success Criteria (Code/technical): given two repos with a milestone of one title, when DependencyReader runs, then the
  Fact holds one milestone with the Cards of both.
  """

  # Not async: the test GitHost is a named process, and the test names the roadmap milestone in the app's config.
  use ExUnit.Case, async: false

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.Core.Facts.Dependencies
  alias Conductor.Inputs.Sensors.GitHost.DependencyReader

  @title "Franco sees the platform's health and capacity in Monitor"

  # The milestone of @title in three repos. dendral-dashboard#240 is on the Board and waits on conductor#601, which is
  # on the Board too; Dendral-Platform#77 is closed and off the Board. Dendral-Platform#78 is in another milestone.
  @monitor "dendral-dashboard#240"
  @conductor "conductor#601"
  @platform "Dendral-Platform#77"
  @other "Dendral-Platform#78"

  setup do
    start_supervised!(Fake)

    saved = Application.get_env(:conductor, :roadmap)

    # The roadmap milestone holds no Card here: this test reads the milestone of the Board Cards only.
    Application.put_env(:conductor, :roadmap,
      repo: "conductor",
      milestone: "Roadmap",
      branch: "roadmap-graph",
      path: "ROADMAP-GRAPH.md"
    )

    on_exit(fn -> Application.put_env(:conductor, :roadmap, saved) end)

    for card <- [@monitor, @conductor, @platform, @other], do: Fake.add_card(card)
    Fake.move(@monitor, "Build")
    Fake.take_off_board(@platform)
    Fake.take_off_board(@other)
    Fake.close(@platform)
    Fake.link_blocker(@monitor, @conductor)

    Fake.add_milestone("dendral-dashboard", 3, "", [@monitor])
    Fake.name_milestone("dendral-dashboard", 3, @title)
    Fake.add_milestone("conductor", 40, "", [@conductor])
    Fake.name_milestone("conductor", 40, @title)
    Fake.add_milestone("Dendral-Platform", 9, "", [@platform])
    Fake.name_milestone("Dendral-Platform", 9, @title)
    Fake.add_milestone("Dendral-Platform", 10, "", [@other])
    Fake.name_milestone("Dendral-Platform", 10, "Platform runs alone")
    :ok
  end

  test "two repos with a milestone of one title: the Fact holds one milestone, keyed by the title, with the Cards of both" do
    %Dependencies{} = fact = DependencyReader.read()

    # One milestone, keyed by its title, that holds the Cards of every repo, and no Card of another milestone. The other
    # milestone is open, so the Fact holds its Cards too, for the Milestones panel (conductor#485).
    assert Enum.sort(Map.keys(fact.members)) == Enum.sort([@title, "Platform runs alone"])
    assert Map.keys(fact.members["Platform runs alone"]) == [@other]

    assert fact.members[@title] |> Map.keys() |> Enum.sort() ==
             Enum.sort([@monitor, @conductor, @platform])

    # A Card of one repo waits on a Card of another repo of the same milestone.
    assert fact.members[@title][@monitor].blockers == [@conductor]
    refute fact.members[@title][@platform].open

    # The Board Cards of both repos carry the one key.
    assert fact.board[@monitor].milestone == @title
    assert fact.board[@conductor].milestone == @title

    # Each Card of a milestone keeps its column on the Board (conductor#569): the Sensor maps it, and the graph decides
    # what it shows. A Card off the Board has none.
    assert fact.members[@title][@monitor].column == "Build"
    assert fact.members[@title][@conductor].column == "Draft"
    assert fact.members[@title][@platform].column == nil

    # The milestone counts its Cards over every repo: 2 open, 1 closed.
    assert %{open: 2, closed: 1} = fact.milestones[@title]
  end
end
