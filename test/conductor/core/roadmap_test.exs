defmodule Conductor.Core.RoadmapTest do
  @moduledoc """
  The roadmap graph is a pure function of the dependencies of the open Cards (conductor#73,
  lib/conductor/core/roadmap.ex), and the CommandPicker picks its redraw only when the roadmap branch does not hold the new graph.
  The edge lists below are recorded from the dependencies of the real Cards of Fri 2026-12-04 (ROADMAP-GRAPH.md).
  """

  use ExUnit.Case, async: true

  alias Conductor.Core.CommandPicker
  alias Conductor.Core.Events.DependenciesChanged
  alias Conductor.Core.Facts.Dependencies
  alias Conductor.Core.Roadmap

  doctest Conductor.Core.Roadmap

  # conductor#49 waits on conductor#57, which waits on conductor#121.
  @chain %{
    "conductor#49" => %{title: "A failed check tries to pass", blockers: ["conductor#57"]},
    "conductor#57" => %{
      title: "Engineer works from the latest Card state",
      blockers: ["conductor#121"]
    },
    "conductor#121" => %{title: "EngineerState Sensor", blockers: []}
  }

  # The milestone of the graph: the Sensor reads its count with the Cards (conductor#302).
  @milestone %{title: "Feature parity", open: 3, closed: 4}

  test "Zero: no open Card gives no layer, no chain and no cycle" do
    text = draw(%{})
    refute text =~ "## Layer"
    assert text =~ "## The longest chain\n\nNo open Card.\n"
    assert text =~ "## Cycles\n\nNone.\n"
  end

  test "One: an edge puts the waiting Card one layer after its blocker" do
    text = draw(Map.delete(@chain, "conductor#49"))

    assert text =~ "  conductor_121 --> conductor_57\n"
    assert text =~ "## Layer 0\n\n- conductor#121: EngineerState Sensor\n"
    assert text =~ "## Layer 1\n\n- conductor#57: Engineer works from the latest Card state\n"
    assert text =~ "  class conductor_121 ready\n"
    assert text =~ "conductor#121 --> conductor#57 (2 Cards)"
  end

  test "Many: the longest chain runs from layer 0 to the latest layer, and the Cards sort by number" do
    text = draw(Map.put(@chain, "conductor#9", %{title: "A Card with no edge", blockers: []}))

    assert text =~
             "## Layer 0\n\n- conductor#9: A Card with no edge\n- conductor#121: EngineerState Sensor\n"

    assert text =~ "## Layer 2\n\n- conductor#49: A failed check tries to pass\n"
    assert text =~ "conductor#121 --> conductor#57 --> conductor#49 (3 Cards)"
    assert text =~ "## Cycles\n\nNone.\n"
  end

  test "A cycle is named, with its Cards, and a Card that waits on it gets no layer" do
    text =
      draw(%{
        "conductor#5" => %{title: "A", blockers: ["conductor#6"]},
        "conductor#6" => %{title: "B", blockers: ["conductor#5"]},
        "conductor#7" => %{title: "C", blockers: ["conductor#6"]},
        "conductor#8" => %{title: "D", blockers: ["conductor#8"]}
      })

    refute text =~ "## Layer"
    assert text =~ "- conductor#5 and conductor#6 wait on each other.\n"
    assert text =~ "- conductor#8 waits on itself.\n"
    assert text =~ "- conductor#7 waits on a cycle."
  end

  test "A closed Card has no node, and its edge goes" do
    # conductor#121 closed: the GitHost Sensor names it no more, but conductor#57 still names it as a blocker.
    text = draw(Map.delete(@chain, "conductor#121"))

    refute text =~ "conductor#121"
    refute text =~ "conductor_121"
    assert text =~ "  conductor_57 --> conductor_49\n"
    assert text =~ "## Layer 0\n\n- conductor#57: "
  end

  test "A double quote of a title does not end the mermaid label" do
    text = draw(%{"conductor#1" => %{title: ~s(The "front" door), blockers: []}})
    assert text =~ ~s(conductor_1["conductor#1: The #quot;front#quot; door"])
  end

  describe "CommandPicker.redraw/1" do
    test "picks no Command when the roadmap branch holds the graph already" do
      assert CommandPicker.redraw(changed(@chain, draw(@chain), "c1")) == []
    end

    test "picks the redraw with the new text, keyed by the text and the commit of the file on its branch" do
      assert [%{command: :redraw_roadmap, card: "roadmap", fingerprint: first, text: text}] =
               CommandPicker.redraw(changed(@chain, "", nil))

      assert text == draw(@chain)

      # The same graph, after a later write of the file: a new fingerprint, so ObanUniqueJob runs it again.
      assert [%{fingerprint: second}] =
               CommandPicker.redraw(changed(@chain, "an older graph", "c2"))

      assert first =~ ~r/\Av1:[0-9a-f]{64}\z/
      refute first == second

      assert [%{fingerprint: ^second}] =
               CommandPicker.redraw(changed(@chain, "an older graph", "c2"))
    end
  end

  # conductor#302: the graph is the burn-down of the milestone.
  test "the first line counts the milestone, and a Card outside it is listed with each Card that waits on it" do
    {text, _fingerprint} =
      Roadmap.redraw(%Dependencies{
        cards: %{
          "conductor#3" => %{title: "C", blockers: ["conductor#1"]},
          "conductor#2" => %{title: "B", blockers: ["conductor#1", "guides#4"]}
        },
        outside: %{"conductor#1" => "Outside", "guides#4" => "A guide"},
        milestone: %{title: "Feature parity", open: 2, closed: 5}
      })

    assert [first, "", "<!-- Conductor draws" <> _ | _] = String.split(text, "\n")
    assert first == "Feature parity: 5 of 7 closed, 2 open."
    refute text =~ "conductor_1"

    assert text =~
             "## Waits on Cards outside the milestone\n\n" <>
               "- conductor#1: Outside, which conductor#2, conductor#3 wait on.\n" <>
               "- guides#4: A guide, which conductor#2 waits on.\n"
  end

  test "no Card outside the milestone gives None." do
    text = draw(@chain)
    assert text =~ ~r/\AFeature parity: 4 of 7 closed, 3 open\.\n\n<!-- Conductor draws/
    assert text =~ "## Waits on Cards outside the milestone\n\nNone.\n"
  end

  # The dependency tray of conductor#427 reads the neighbours of one Card from the edges of the open Cards.
  test "neighbours/2 gives the Cards one Card waits on and the Cards that wait on it, the same each time" do
    edges = Roadmap.edges(%Dependencies{cards: @chain, milestone: @milestone})
    assert edges == [{"conductor#57", "conductor#49"}, {"conductor#121", "conductor#57"}]

    assert Roadmap.neighbours("conductor#57", edges) ==
             %{waits_on: ["conductor#121"], waited_by: ["conductor#49"]}

    assert Roadmap.neighbours("conductor#121", edges) == %{
             waits_on: [],
             waited_by: ["conductor#57"]
           }

    assert Roadmap.neighbours("conductor#9", edges) == %{waits_on: [], waited_by: []}

    # Pure: the order of the edges, and a repeated edge, change nothing.
    shuffled = Enum.shuffle(edges ++ edges)

    assert Roadmap.neighbours("conductor#57", shuffled) ==
             Roadmap.neighbours("conductor#57", edges)

    # Each list sorts by repo, then by number as a number.
    many = for n <- [10, 9, 100], do: {"conductor##{n}", "conductor#1"}

    assert Roadmap.neighbours("conductor#1", many).waits_on ==
             ["conductor#9", "conductor#10", "conductor#100"]
  end

  # The text that Roadmap draws for `cards`, when the roadmap branch has no graph file yet.
  defp draw(cards) do
    {text, _fingerprint} =
      Roadmap.redraw(%Dependencies{cards: cards, milestone: @milestone, drawn: "", commit: nil})

    text
  end

  defp changed(cards, drawn, commit),
    do: %DependenciesChanged{
      dependencies: %Dependencies{
        cards: cards,
        milestone: @milestone,
        drawn: drawn,
        commit: commit
      }
    }
end
