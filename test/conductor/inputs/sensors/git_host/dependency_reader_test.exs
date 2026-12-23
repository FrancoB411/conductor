defmodule Conductor.Inputs.Sensors.GitHost.DependencyReaderTest do
  @moduledoc """
  The unit test of card 483: a milestone holds its Cards from every repo. `DependencyReader.read/0` reads the Fake
  GitHost, where three repos each hold a milestone of one title, and the test reads the `Dependencies` Fact that it
  gives, with no StateKeeper and no tray.

  Success Criteria (Code/technical): given two repos with a milestone of one title, when DependencyReader runs, then the
  Fact holds one milestone with the Cards of both.

  Card 499 keeps the rule "The Sensor reads the Cards of a closed milestone once, not on each read": given a closed
  milestone whose graph the kept roadmap holds with the same close date, the reader reads no Cards of it.

  conductor#715: the Fact names each repo whose milestone of a title is still open, with the address of its page.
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
    %Dependencies{} = fact = DependencyReader.read(%{})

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

  # Rule: the Sensor reads the Cards of a closed milestone once, not on each read (conductor#499).
  test "a closed milestone: the first read reads its Cards, a later read keeps its graph and reads none, and a new close reads it again" do
    Fake.close(@other)
    Fake.close_milestone_at("Dendral-Platform", 10, ~U[2026-12-16 18:00:00Z])

    first = DependencyReader.read(%{})

    # The Fact holds the closed milestone, with its close date and its graph.
    assert %{state: "closed", closed_at: ~U[2026-12-16 18:00:00Z], open: 0, closed: 1} =
             first.milestones["Platform runs alone"]

    assert %{@other => %{open: false, blockers: []}} = first.members["Platform runs alone"]
    assert %{state: "open", closed_at: nil} = first.milestones[@title]

    # The next read, with the roadmap that the StateKeeper keeps of the first Fact: no list of the Cards of the closed
    # milestone, and no dependency list of its Cards. Its graph and its count stay.
    cards = Fake.reads(:milestone_cards)
    blockers = Fake.reads(:blockers)
    second = DependencyReader.read(kept(first))

    assert Fake.reads(:milestone_cards) - cards == 1, "only the open milestone's Cards"
    assert Fake.reads(:blockers) - blockers == 3, "only the Cards of the open milestone"
    assert second.members == first.members
    assert second.milestones == first.milestones
    assert second.other_blockers == first.other_blockers

    # The Owner opens the milestone and closes it again: a new close date, so the reader reads its Cards again.
    Fake.close_milestone_at("Dendral-Platform", 10, ~U[2026-12-18 18:00:00Z])
    cards = Fake.reads(:milestone_cards)
    third = DependencyReader.read(kept(second))

    assert Fake.reads(:milestone_cards) - cards == 2
    assert third.milestones["Platform runs alone"].closed_at == ~U[2026-12-18 18:00:00Z]
  end

  # The GitHost can give a closed milestone with no time of its close, or with a text that is no time. The reader then
  # gives no close, and the page sorts it last (conductor#499). The read of every other milestone goes on.
  for close <- [nil, "not a time"] do
    test "a closed milestone with the close #{inspect(close)}: the Fact holds it closed with no close, and reads it once" do
      Fake.close(@other)
      Fake.close_milestone_at("Dendral-Platform", 10, unquote(close))

      first = DependencyReader.read(%{})

      assert %{state: "closed", closed_at: nil, open: 0, closed: 1} =
               first.milestones["Platform runs alone"]

      assert %{state: "open"} = first.milestones[@title]

      cards = Fake.reads(:milestone_cards)
      second = DependencyReader.read(kept(first))

      assert Fake.reads(:milestone_cards) - cards == 1, "only the open milestone's Cards"
      assert second.members == first.members
    end
  end

  # conductor#715: two open repo milestones of one title and one closed, then each of them closed.
  test "the Fact names each repo whose milestone of a title is still open, with its link, and none once all are closed" do
    Fake.close_milestone_at("Dendral-Platform", 9, ~U[2026-12-22 13:00:00Z])
    {:ok, listed} = Fake.milestones()
    urls = for %{title: @title} = m <- listed, into: %{}, do: {m.repo, m.url}

    assert DependencyReader.read(%{}).milestones[@title].open_in == [
             %{repo: "conductor", url: urls["conductor"]},
             %{repo: "dendral-dashboard", url: urls["dendral-dashboard"]}
           ]

    for {repo, id} <- [{"conductor", 40}, {"dendral-dashboard", 3}],
        do: Fake.close_milestone_at(repo, id, ~U[2026-12-22 14:00:00Z])

    assert %{state: "closed", open_in: []} = DependencyReader.read(%{}).milestones[@title]
  end

  # The roadmap that the StateKeeper keeps of `fact` (`StateKeeper.roadmap/0`), as the GitHost Sensor passes it.
  defp kept(fact),
    do: %{milestones: fact.milestones, graphs: fact.members, other_blockers: fact.other_blockers}
end
