defmodule Conductor.Adapters.GitHost.Gitea.RoadmapTest do
  # dendral/conductor#73: the Gitea module reads the dependencies of the open Cards and the roadmap graph file from
  # recorded real Gitea answers (test/cassettes/gitea_open_cards.json, gitea_blockers.json, gitea_file.json and
  # gitea_file_none.json), each recorded with read-only calls on Fri 2026-12-04. It proposes a new graph file through
  # the Gitea twin, since a recorded proposal would change the real repo.
  use ExUnit.Case, async: true

  import Conductor.Adapters.GitHost.Gitea.Cassette, only: [with_gitea_stub: 2]

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin

  test "reads the open issues of a repo with their titles, and no pull request" do
    with_gitea_stub("gitea_open_cards", fn ->
      assert {:ok, cards} = Gitea.open_cards("conductor")

      assert %{card: "conductor#73", title: "When a Card merges" <> _} =
               Enum.find(cards, &(&1.card == "conductor#73"))

      assert Enum.all?(cards, &(&1.card =~ ~r/\Aconductor#\d+\z/))
    end)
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
               Gitea.file("conductor", "ROADMAP-GRAPH.md")

      assert text =~ "# Roadmap Graph"
      assert text =~ "```mermaid"
    end)
  end

  test "a file that master lacks is the empty text with no commit" do
    with_gitea_stub("gitea_file_none", fn ->
      assert Gitea.file("conductor", "NO-SUCH-FILE.md") == {:ok, %{text: "", commit: nil}}
    end)
  end

  describe "propose_file/4 on the Gitea twin" do
    setup do
      Twin.new_org()
      card = Twin.add_card("graphs")
      {:ok, %{card: card}}
    end

    test "writes the file on master through a pull request that merges when its checks pass" do
      assert Gitea.propose_file("graphs", "GRAPH.md", "one\n", "Redraw") == :ok
      assert Twin.file("graphs", "GRAPH.md") == "one\n"
      assert [%{merged: true}] = Twin.pulls("graphs")

      # A change of a file that master holds: Gitea's PUT names the blob it changes.
      assert Gitea.propose_file("graphs", "GRAPH.md", "two\n", "Redraw") == :ok
      assert Twin.file("graphs", "GRAPH.md") == "two\n"
      assert {:ok, %{text: "two\n", commit: commit}} = Gitea.file("graphs", "GRAPH.md")
      assert is_binary(commit)
    end

    test "proposes nothing when an open proposal holds the text, and closes an older proposal", %{
      card: card
    } do
      # The merge fails once, so the first proposal stays open.
      Twin.fail(card, :merge, 500)

      assert {:error, "Gitea answered 500: " <> _} =
               Gitea.propose_file("graphs", "GRAPH.md", "one\n", "Redraw")

      assert [%{state: "open", number: first}] = Twin.pulls("graphs")

      # The same text again: the open proposal holds it already.
      assert Gitea.propose_file("graphs", "GRAPH.md", "one\n", "Redraw") == :ok
      assert [%{state: "open"}] = Twin.pulls("graphs")

      # A new text: the older proposal closes, and the new one merges.
      assert Gitea.propose_file("graphs", "GRAPH.md", "two\n", "Redraw") == :ok

      assert [%{number: ^first, state: "closed", merged: false}, %{merged: true}] =
               Twin.pulls("graphs")

      assert Twin.file("graphs", "GRAPH.md") == "two\n"
    end

    test "a failed read of the file is an error, not an empty file", %{card: card} do
      Twin.fail(card, :contents, 500)
      assert {:error, "Gitea answered 500: " <> _} = Gitea.file("graphs", "GRAPH.md")
    end

    test "a failed close of an older proposal stops the new proposal", %{card: card} do
      Twin.fail(card, :merge, 500)
      assert {:error, _} = Gitea.propose_file("graphs", "GRAPH.md", "one\n", "Redraw")

      Twin.fail(card, :edit_pull, 500)

      assert {:error, "Gitea answered 500: " <> _} =
               Gitea.propose_file("graphs", "GRAPH.md", "two\n", "Redraw")

      assert [%{state: "open"}] = Twin.pulls("graphs")
      assert Twin.file("graphs", "GRAPH.md") == nil
    end
  end
end
