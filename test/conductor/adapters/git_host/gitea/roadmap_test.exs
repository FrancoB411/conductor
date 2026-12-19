defmodule Conductor.Adapters.GitHost.Gitea.RoadmapTest do
  # dendral/conductor#73: the Gitea module reads the dependencies of the open Cards and the roadmap graph file from
  # recorded real Gitea answers (test/cassettes/gitea_blockers.json, gitea_file.json and gitea_file_none.json), each recorded with read-only calls on Fri 2026-12-04. It writes a graph file on a branch
  # through the Gitea twin, since a recorded write would change the real repo (conductor#161).
  use ExUnit.Case, async: true

  import Conductor.Adapters.GitHost.Gitea.Cassette, only: [with_gitea_stub: 2]

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin

  # dendral/conductor#302: built on Sun 2026-12-06 from two read-only reads of the real Gitea through the Gitea MCP
  # server (the open issues of the milestone "Feature parity", and the milestone), since the Engineer's session held no
  # Gitea token for RECORD_CASSETTES=1. They keep the answer fields that the Adapter and the twin Contract read.
  test "reads only the open issues of the milestone, by its title" do
    with_gitea_stub("gitea_open_cards_milestone", fn ->
      assert {:ok, cards} = Gitea.open_cards("conductor", "Feature parity")
      assert length(cards) == 17
      assert %{card: "conductor#302", title: "The roadmap graph shows only" <> _} = hd(cards)
      refute Enum.any?(cards, &(&1.card == "conductor#73"))
    end)
  end

  test "reads the count of open and closed issues of a milestone, by its title" do
    with_gitea_stub("gitea_milestone", fn ->
      assert {:ok, %{id: 1, title: "Feature parity", state: "open", open: 17, closed: 37}} =
               Gitea.milestone("conductor", "Feature parity")
    end)
  end

  # dendral/conductor#425: built on Sat 2026-12-12 from a read-only read of the milestone 4 "Usability" through the
  # Gitea MCP server, as the cassettes of conductor#302 were.
  test "reads a milestone by its id, with its description, its state and the address of its page" do
    with_gitea_stub("gitea_milestone_epic", fn ->
      assert {:ok, milestone} = Gitea.milestone("conductor", "4")
      assert %{id: 4, title: "Usability", state: "open", open: 5, closed: 3} = milestone
      assert milestone.description =~ "no friction"

      # The address names the public url of config, not the address that Conductor calls (conductor#505).
      assert milestone.url == "https://git.dendral.net/dendral/conductor/milestone/4"
    end)
  end

  # dendral/conductor#465: the open Cards of one column of the Board, from the recorded real answer of the Build column
  # (test/cassettes/gitea_cards_in_build.json): each with its title and the title of its milestone, nil for none.
  test "reads the open Cards of a column of the Board with their titles and milestones" do
    with_gitea_stub("gitea_cards_in_build", fn ->
      assert {:ok, [%{card: "conductor#20", title: title, milestone: nil} | _rest]} =
               Gitea.open_cards_in("Build")

      assert title =~ "Conductor moves a Card"
    end)
  end

  # dendral/conductor#465: on the Gitea twin, a Card of another repo keeps its repo and its milestone, and a closed Card
  # of the column goes.
  test "reads the open Cards of a column in any repo of the org, each with its milestone" do
    Twin.new_org()
    platform = Twin.add_card("Dendral-Platform")
    Twin.add_milestone("Dendral-Platform", "Franco reaches everything from anywhere")
    Twin.put_milestone(platform, "Franco reaches everything from anywhere")
    alone = Twin.add_card("conductor")
    closed = Twin.add_card("conductor")
    Twin.close(closed)

    assert {:ok, cards} = Gitea.open_cards_in("Draft")

    assert Enum.sort(cards) == [
             %{
               card: platform,
               title: "Card 1 of Dendral-Platform",
               milestone: "Franco reaches everything from anywhere"
             },
             %{card: alone, title: "Card 1 of conductor", milestone: nil}
           ]
  end

  # dendral/conductor#476, dendral/conductor#483: on the Gitea twin, every Card of a milestone title, open and closed,
  # in every repo that has a milestone of that title, for the milestone graph of the tray; a Card of another milestone
  # stays out. A blocker names the title of its milestone.
  test "reads every Card of a milestone title in every repo, open and closed, and a blocker names its milestone" do
    Twin.new_org()
    Twin.add_milestone("conductor", "Ship the graph")
    Twin.add_milestone("Dendral-Platform", "Ship the graph")
    Twin.add_milestone("Dendral-Platform", "Platform runs alone")
    open = Twin.add_card("conductor")
    closed = Twin.add_card("conductor")
    other = Twin.add_card("conductor")
    platform = Twin.add_card("Dendral-Platform")
    stranger = Twin.add_card("Dendral-Platform")
    for card <- [open, closed, platform], do: Twin.put_milestone(card, "Ship the graph")
    Twin.put_milestone(stranger, "Platform runs alone")
    Twin.close(closed)
    Twin.depend(open, stranger)

    assert {:ok, cards} = Gitea.milestone_cards("Ship the graph")

    assert Enum.sort(cards) == [
             %{card: platform, title: "Card 1 of Dendral-Platform", open: true},
             %{card: open, title: "Card 1 of conductor", open: true},
             %{card: closed, title: "Card 2 of conductor", open: false}
           ]

    refute Enum.any?(cards, &(&1.card in [other, stranger]))

    assert {:ok, [%{card: ^stranger, open: true, milestone: "Platform runs alone"}]} =
             Gitea.blockers(open)
  end

  # Gitea drops its `milestones` filter for a title that no milestone holds, and gives every issue of the org: the
  # Adapter keeps none of them.
  test "a milestone title that no repo holds gives no Card" do
    Twin.new_org()
    Twin.add_milestone("conductor", "Ship the graph")
    card = Twin.add_card("conductor")
    Twin.add_card("conductor")
    Twin.put_milestone(card, "Ship the graph")

    assert {:ok, []} = Gitea.milestone_cards("No such milestone")
  end

  # dendral/conductor#485: on the Gitea twin, each milestone of each repo of the org, for the Milestones panel. One
  # title in two repos comes once for each repo. A closed milestone comes too, with the time of its close, for the
  # Shipped panel (conductor#499).
  test "reads each milestone of each repo of the org, open and closed, with its id, its page, its count and its close" do
    Twin.new_org()
    Twin.add_milestone("conductor", "Ship the graph")
    Twin.add_milestone("Dendral-Platform", "Ship the graph")
    Twin.add_milestone("Dendral-Platform", "Old work")
    card = Twin.add_card("conductor")
    Twin.put_milestone(card, "Ship the graph")
    Twin.close_milestone("Dendral-Platform", "Old work", ~U[2026-12-16 18:04:05Z])

    assert {:ok, milestones} = Gitea.milestones()

    assert milestones |> Enum.sort_by(&{&1.repo, &1.id}) |> Enum.map(&Map.delete(&1, :url)) == [
             %{
               repo: "Dendral-Platform",
               id: 1,
               title: "Ship the graph",
               open: 0,
               closed: 0,
               state: "open",
               closed_at: nil
             },
             %{
               repo: "Dendral-Platform",
               id: 2,
               title: "Old work",
               open: 0,
               closed: 0,
               state: "closed",
               closed_at: ~U[2026-12-16 18:04:05Z]
             },
             %{
               repo: "conductor",
               id: 1,
               title: "Ship the graph",
               open: 1,
               closed: 0,
               state: "open",
               closed_at: nil
             }
           ]

    for m <- milestones,
        do: assert(URI.parse(m.url).path == "/dendral/#{m.repo}/milestone/#{m.id}")

    # A failed read of one repo's milestones fails the whole read: the Sensor keeps its last Fact.
    Twin.fail(card, :milestones, 500)
    assert {:error, _reason} = Gitea.milestones()
  end

  test "reads the Cards that a Card waits on, open or closed" do
    with_gitea_stub("gitea_blockers", fn ->
      assert {:ok, blockers} = Gitea.blockers("conductor#57")

      assert Enum.sort(Enum.map(blockers, &{&1.card, &1.open})) ==
               [{"conductor#53", false}, {"conductor#66", false}, {"conductor#72", false}]
    end)
  end

  test "reads a file on master with the commit that last changed it" do
    with_gitea_stub("gitea_file", fn ->
      assert {:ok, %{text: text, commit: "0239c297fc2f4348ebd2c7588eafd30b39d9ec72"}} =
               Gitea.file("conductor", "master", "ROADMAP-GRAPH.md")

      assert text =~ "# Roadmap Graph"
      assert text =~ "```mermaid"
    end)
  end

  test "a file that master lacks is the empty text with no commit" do
    with_gitea_stub("gitea_file_none", fn ->
      assert Gitea.file("conductor", "master", "NO-SUCH-FILE.md") ==
               {:ok, %{text: "", commit: nil}}
    end)
  end

  describe "write_file/5 on the Gitea twin" do
    setup do
      Twin.new_org()
      card = Twin.add_card("graphs")
      Twin.commit_file("graphs", "README.md", "# Graphs\n")
      {:ok, %{card: card}}
    end

    test "makes the missing branch from master and writes the file on it, with no pull request" do
      master = Twin.branch("graphs", "master")
      assert Twin.branch("graphs", "graph") == nil

      assert Gitea.write_file("graphs", "graph", "GRAPH.md", "one\n", "Redraw") == :ok

      assert Twin.file("graphs", "graph", "GRAPH.md") == "one\n"
      assert Twin.file("graphs", "graph", "README.md") == "# Graphs\n"
      assert Twin.branch("graphs", "master") == master
      assert Twin.pulls("graphs") == []
    end

    test "changes the file on the branch with its current blob, in a new commit" do
      assert Gitea.write_file("graphs", "graph", "GRAPH.md", "one\n", "Redraw") == :ok
      assert {:ok, %{text: "one\n", commit: first}} = Gitea.file("graphs", "graph", "GRAPH.md")

      assert Gitea.write_file("graphs", "graph", "GRAPH.md", "two\n", "Redraw") == :ok
      assert {:ok, %{text: "two\n", commit: second}} = Gitea.file("graphs", "graph", "GRAPH.md")

      assert is_binary(first) and is_binary(second) and first != second
      assert Twin.file("graphs", "master", "GRAPH.md") == nil
    end

    test "writes the file on a branch that exists but lacks it" do
      assert Gitea.write_file("graphs", "graph", "OTHER.md", "x\n", "Other") == :ok
      assert Gitea.write_file("graphs", "graph", "GRAPH.md", "one\n", "Redraw") == :ok
      assert Twin.file("graphs", "graph", "GRAPH.md") == "one\n"
      assert Twin.file("graphs", "graph", "OTHER.md") == "x\n"
    end

    test "a branch made from a master that holds the file changes that file" do
      Twin.commit_file("graphs", "GRAPH.md", "old\n")
      assert Gitea.write_file("graphs", "graph", "GRAPH.md", "new\n", "Redraw") == :ok
      assert Twin.file("graphs", "graph", "GRAPH.md") == "new\n"
      assert Twin.file("graphs", "master", "GRAPH.md") == "old\n"
    end

    test "a failed read of the file is an error, not an empty file", %{card: card} do
      Twin.fail(card, :contents, 500)
      assert {:error, "Gitea answered 500: " <> _} = Gitea.file("graphs", "graph", "GRAPH.md")
    end

    test "a failed read of the file stops the write, and makes no branch", %{card: card} do
      Twin.fail(card, :contents, 500)

      assert {:error, "Gitea answered 500: " <> _} =
               Gitea.write_file("graphs", "graph", "GRAPH.md", "one\n", "Redraw")

      assert Twin.branch("graphs", "graph") == nil
    end

    test "a failed make of the branch stops the write", %{card: card} do
      Twin.fail(card, :create_branch, 500)

      assert {:error, "Gitea answered 500: " <> _} =
               Gitea.write_file("graphs", "graph", "GRAPH.md", "one\n", "Redraw")

      assert Twin.branch("graphs", "graph") == nil
    end
  end
end
