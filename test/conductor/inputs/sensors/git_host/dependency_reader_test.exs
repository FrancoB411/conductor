defmodule Conductor.Inputs.Sensors.GitHost.DependencyReaderTest do
  @moduledoc """
  The unit test of `DependencyReader.read/1` on the Gitea twin, with no StateKeeper and no tray. Three repos of the twin
  each hold a milestone of one title, and the test reads the `Dependencies` Fact.

  Card 483: a milestone holds its Cards from every repo. Given two repos with a milestone of one title, when
  DependencyReader runs, then the Fact holds one milestone with the Cards of both.

  Card 499: the reader reads the blockers of the Cards of a closed milestone once, not on each read.

  Card 797 keeps the rule "A pass in which no Card changed sends at most 3 requests".

  conductor#715: the Fact names each repo whose milestone of a title is still open, with the address of its page.
  """

  # Not async: the test names the GitHost Adapter and the roadmap milestone in the app's config.
  use ExUnit.Case, async: false
  use ExUnitProperties

  alias Conductor.Adapters.GitHost
  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.BoardActions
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
    Twin.new_org()
    Twin.add_milestone("conductor", "Roadmap")
    BoardActions.use_git_host(Gitea)

    saved = Application.get_env(:conductor, :roadmap)

    # The roadmap milestone holds no Card here: this test reads the milestone of the Board Cards only.
    Application.put_env(:conductor, :roadmap,
      repo: "conductor",
      milestone: "Roadmap",
      branch: "roadmap-graph",
      path: "ROADMAP-GRAPH.md"
    )

    on_exit(fn -> Application.put_env(:conductor, :roadmap, saved) end)

    for card <- [@monitor, @conductor, @platform, @other], do: Twin.put_card(card)
    Twin.move(@monitor, "Build")
    Twin.take_off_board(@platform)
    Twin.take_off_board(@other)
    Twin.close(@platform)
    Twin.depend(@monitor, @conductor)

    Twin.hold_milestone("dendral-dashboard", 3, @title, [@monitor])
    Twin.hold_milestone("conductor", 40, @title, [@conductor])
    Twin.hold_milestone("Dendral-Platform", 9, @title, [@platform])
    Twin.hold_milestone("Dendral-Platform", 10, "Platform runs alone", [@other])
    :ok
  end

  test "two repos with a milestone of one title: the Fact holds one milestone, keyed by the title, with the Cards of both" do
    %Dependencies{} = fact = DependencyReader.read(nil)

    # One milestone, keyed by its title, that holds the Cards of every repo, and no Card of another milestone. The other
    # milestone is open, so the Fact holds its Cards too, for the Milestones panel (conductor#485).
    assert Enum.sort(Map.keys(fact.members)) ==
             Enum.sort([@title, "Platform runs alone", "Roadmap"])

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
  test "a closed milestone: the full read of the hour reads no dependency list of its Cards, and shows a new close" do
    Twin.close(@other)
    Twin.close_milestone("Dendral-Platform", "Platform runs alone", ~U[2026-12-16 18:00:00Z])

    first = DependencyReader.read(nil)

    # The Fact holds the closed milestone, with its close date and its graph.
    assert %{state: "closed", closed_at: ~U[2026-12-16 18:00:00Z], open: 0, closed: 1} =
             first.milestones["Platform runs alone"]

    assert %{@other => %{open: false, blockers: []}} = first.members["Platform runs alone"]
    assert %{state: "open", closed_at: nil} = first.milestones[@title]

    Twin.pass_time(3600)
    {second, requests} = Twin.requests(fn -> DependencyReader.read(first.read) end)

    assert dependencies(requests) == Enum.sort([@monitor, @conductor, @platform])
    assert graph(second) == graph(first)

    # The Owner opens the milestone and closes it again: a new close date, and the Cards did not change.
    Twin.close_milestone("Dendral-Platform", "Platform runs alone", ~U[2026-12-18 18:00:00Z])
    Twin.pass_time(3600)
    third = DependencyReader.read(second.read)
    assert third.milestones["Platform runs alone"].closed_at == ~U[2026-12-18 18:00:00Z]
  end

  # The GitHost can give a closed milestone with no time of its close, or with a text that is no time. The reader then
  # gives no close, and the page sorts it last (conductor#499). The read of every other milestone goes on.
  for close <- [nil, "not a time"] do
    test "a closed milestone with the close #{inspect(close)}: the Fact holds it closed with no close" do
      Twin.close(@other)
      Twin.close_milestone("Dendral-Platform", "Platform runs alone", unquote(close))

      fact = DependencyReader.read(nil)

      assert %{state: "closed", closed_at: nil, open: 0, closed: 1} =
               fact.milestones["Platform runs alone"]

      assert %{state: "open"} = fact.milestones[@title]
    end
  end

  describe "a pass after the first (conductor#797)" do
    # Rule: a pass in which no Card changed sends at most 3 requests.
    test "Zero: a pass in which no Card changed sends at most 3 requests, and gives the same graph" do
      first = DependencyReader.read(nil)
      {second, requests} = Twin.requests(fn -> DependencyReader.read(first.read) end)

      assert length(requests) <= 3, inspect(requests)
      assert graph(second) == graph(first)

      # The hour is not over yet.
      Twin.pass_time(3500)
      {_third, requests} = Twin.requests(fn -> DependencyReader.read(second.read) end)
      assert length(requests) <= 3, inspect(requests)
    end

    test "Zero: an organization with no Card gives an empty graph, and the next pass finds its first Card" do
      Twin.new_org()
      Twin.add_milestone("conductor", "Roadmap")
      first = DependencyReader.read(nil)
      assert first.members == %{"Roadmap" => %{}}

      Twin.put_card("conductor#1")
      assert %{"conductor#1" => _card} = DependencyReader.read(first.read).board
    end

    test "a new roadmap milestone, which changes no Card, shows at the next pass" do
      first = DependencyReader.read(nil)
      Twin.add_milestone("conductor", "Next")
      roadmap = Application.fetch_env!(:conductor, :roadmap)
      Application.put_env(:conductor, :roadmap, Keyword.put(roadmap, :milestone, "Next"))

      second = DependencyReader.read(first.read)
      assert %{state: "open", open: 0, closed: 0} = second.milestones["Next"]
    end

    test "One: with one changed Card of 155, the reader reads exactly one dependency list" do
      cards = for n <- 1..151, do: Twin.put_card("conductor##{1000 + n}")
      Twin.hold_milestone("conductor", 41, "v0.3.0", cards)
      first = DependencyReader.read(nil)
      assert map_size(first.read.cards) == 155

      Twin.title("conductor#1077", "A new title")
      {second, requests} = Twin.requests(fn -> DependencyReader.read(first.read) end)

      assert dependencies(requests) == ["conductor#1077"]
      assert second.members["v0.3.0"]["conductor#1077"].title == "A new title"
    end

    test "Exceptions: after a failed search, the next pass asks from the same time" do
      first = DependencyReader.read(nil)
      Twin.title(@monitor, "A new title")
      Twin.fail_board(:search_issues, 500)
      assert_raise MatchError, fn -> DependencyReader.read(first.read) end

      {second, requests} = Twin.requests(fn -> DependencyReader.read(first.read) end)
      assert dependencies(requests) == [@monitor]
      assert second.members[@title][@monitor].title == "A new title"
    end

    test "Exceptions: a failed dependency list fails the pass, so no change is lost" do
      first = DependencyReader.read(nil)
      Twin.title(@monitor, "A new title")
      Twin.fail(@monitor, :dependencies, 500)
      assert_raise MatchError, fn -> DependencyReader.read(first.read) end
    end

    # `updated_at` has whole seconds: a link in the same second as the read before it changes no `updated_at`.
    test "Boundaries: a second change in the second of the read shows after the next pass, which reads the Card once more" do
      first = DependencyReader.read(nil)
      Twin.tick(0)
      Twin.title(@monitor, "A new title")
      second = DependencyReader.read(first.read)
      Twin.depend(@monitor, @other)
      Twin.tick(1)
      Twin.pass_time(1)

      third = DependencyReader.read(second.read)

      assert Enum.sort(third.members[@title][@monitor].blockers) ==
               Enum.sort([@conductor, @other])

      {_fourth, requests} = Twin.requests(fn -> DependencyReader.read(third.read) end)
      assert length(requests) <= 3, inspect(requests)
    end

    test "a new title of a milestone, which changes no Card, shows at the next full read" do
      first = DependencyReader.read(nil)
      Twin.rename_milestone("Dendral-Platform", "Platform runs alone", "Platform runs")
      second = DependencyReader.read(first.read)
      assert Map.has_key?(second.members, "Platform runs alone")

      Twin.pass_time(3600)
      third = DependencyReader.read(second.read)
      assert Map.keys(third.members["Platform runs"]) == [@other]
      refute Map.has_key?(third.members, "Platform runs alone")
    end

    # The twin holds one org, so the Adapter's answer names the blocker of the other org here.
    test "a blocker of another org keeps its answer until the full read, also for a Card of a closed milestone" do
      Twin.close(@other)
      Twin.close_milestone("Dendral-Platform", "Platform runs alone")
      stranger = %{card: "acme/tools#5", title: "Of acme", open: true, milestone: nil}

      Mimic.stub(GitHost, :blockers, fn card ->
        if card in [@conductor, @other], do: {:ok, [stranger]}, else: {:ok, []}
      end)

      first = DependencyReader.read(nil)
      assert first.other_blockers["acme/tools#5"] == %{title: "Of acme", milestone: nil}

      Mimic.stub(GitHost, :blockers, fn _card -> {:ok, [%{stranger | open: false}]} end)
      assert graph(DependencyReader.read(first.read)) == graph(first)

      Twin.pass_time(3600)
      second = DependencyReader.read(first.read)
      assert second.members[@title][@conductor].blockers == []
      assert second.members["Platform runs alone"][@other].blockers == ["acme/tools#5"]
    end
  end

  # Success Criteria: given any order of changes, when the passes end, then the kept graph is equal to the graph of a
  # full read. Some changes share one second of Gitea's clock.
  property "after any changes and passes, the kept graph is the graph of a full read" do
    names = for n <- 1..6, do: "conductor##{n}"
    card = member_of(names)

    change =
      one_of([
        {:depend, card, card},
        {:undepend, card, card},
        {:title, card, member_of(["One", "Two"])},
        {:put_milestone, card, member_of(["M1", "M2"])},
        {:move, card, member_of(["Draft", "Build", "Review", "Done"])},
        {:close, card},
        {:reopen, card},
        {:leave_milestone, card},
        {:take_off_board, card},
        {:tick, member_of([0, 1])},
        constant({:pass}),
        constant({:failed_pass})
      ])

    check all(changes <- list_of(change, max_length: 25), max_runs: 60) do
      Twin.new_org()
      for name <- names, do: Twin.put_card(name)
      for title <- ["Roadmap", "M1", "M2"], do: Twin.add_milestone("conductor", title)

      kept = Enum.reduce(changes, DependencyReader.read(nil).read, &step/2)

      # The passes end after the last change: time goes on, and the next pass runs.
      Twin.pass_time(1)
      assert graph(DependencyReader.read(kept)) == graph(DependencyReader.read(nil))
    end
  end

  defp step({:pass}, kept), do: DependencyReader.read(kept).read

  defp step({:failed_pass}, kept) do
    Twin.fail_board(:search_issues, 500)
    assert_raise MatchError, fn -> DependencyReader.read(kept) end
    kept
  end

  defp step({:depend, card, card}, kept), do: kept

  defp step(change, kept) do
    [name | args] = Tuple.to_list(change)
    apply(Twin, name, args)
    kept
  end

  # conductor#715: two open repo milestones of one title and one closed, then each of them closed.
  test "the Fact names each repo whose milestone of a title is still open, with its link, and none once all are closed" do
    Twin.close_milestone("Dendral-Platform", @title, ~U[2026-12-22 13:00:00Z])
    {:ok, listed} = Gitea.milestones()
    urls = for %{title: @title} = m <- listed, into: %{}, do: {m.repo, m.url}

    assert DependencyReader.read(nil).milestones[@title].open_in == [
             %{repo: "conductor", url: urls["conductor"]},
             %{repo: "dendral-dashboard", url: urls["dendral-dashboard"]}
           ]

    for repo <- ["conductor", "dendral-dashboard"],
        do: Twin.close_milestone(repo, @title, ~U[2026-12-22 14:00:00Z])

    assert %{state: "closed", open_in: []} = DependencyReader.read(nil).milestones[@title]
  end

  # The Fact with no `read`: what the StateKeeper compares and the page shows.
  defp graph(fact), do: %{fact | read: nil}

  # The Cards whose dependency list the reader read, each once for each read.
  defp dependencies(requests),
    do: Enum.sort(for {:dependencies, card} <- requests, do: card)
end
