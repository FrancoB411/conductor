defmodule Conductor.Core.ShortcutsTest do
  @moduledoc """
  The tags that a Card fixes, and the comment of each search for them (dendral/conductor#198;
  lib/conductor/core/shortcuts.ex). Unit level: pure functions of texts.
  """

  use ExUnit.Case, async: true

  alias Conductor.Core.Facts.Shortcuts, as: Fact
  alias Conductor.Core.Shortcuts

  describe "listed/2" do
    # Zero: a text with no `Fixes shortcuts:` line, and a line that only quotes the words later in it.
    test "a text with no line lists no tag" do
      assert Shortcuts.listed("conductor#198", "") == []

      assert Shortcuts.listed(
               "conductor#198",
               "The Card says `Fixes shortcuts: [sc-0f9566ea] (conductor)` in a quote."
             ) == []
    end

    # One: the form of the guide.
    test "a line lists its tag with its repo" do
      assert Shortcuts.listed("conductor#198", "Fixes shortcuts: [sc-0f9566ea] (conductor)\n") ==
               ["conductor/sc-0f9566ea"]
    end

    # Many: several ids on a line, several lines, another repo, a repeat, and a line with no repo.
    test "each line lists its ids, sorted and each once, and a line with no repo names the Card's repo" do
      body = """
      ### Now We Can
      Fixes shortcuts: [sc-0000000b], [sc-0000000a] (harness)
        Fixes shortcuts: [sc-0000000c] [sc-0000000a] (conductor)
      Fixes shortcuts: [sc-0000000a] (harness)
      Fixes shortcuts: [sc-0000000d]
      """

      assert Shortcuts.listed("conductor#198", body) == [
               "conductor/sc-0000000a",
               "conductor/sc-0000000c",
               "conductor/sc-0000000d",
               "harness/sc-0000000a",
               "harness/sc-0000000b"
             ]
    end

    # Boundaries: an id that is not 8 hex digits is no tag.
    test "an id of another form is no tag" do
      assert Shortcuts.listed(
               "conductor#198",
               "Fixes shortcuts: [sc-123] [sc-0F9566EA] (conductor)"
             ) ==
               []
    end
  end

  describe "text/3 and searches/1" do
    test "a search that finds no tag says so, and its marker reads back with nothing that stays" do
      text = Shortcuts.text("c0ffee1", ["conductor/sc-0f9566ea"], [])

      assert text =~ "none stays"
      assert text =~ "<!-- shortcuts commit=c0ffee1 listed=conductor/sc-0f9566ea stays= -->"

      assert Shortcuts.searches([text]) == [
               %{commit: "c0ffee1", listed: ["conductor/sc-0f9566ea"], stays: []}
             ]
    end

    test "a search that finds tags names each tag with its file and line, and its marker names each tag once" do
      found = [
        %{tag: "conductor/sc-0f9566ea", path: "lib/report.ex", line: 2},
        %{tag: "conductor/sc-0f9566ea", path: "lib/other.ex", line: 9},
        %{tag: "harness/sc-0000000a", path: "README.md", line: 1}
      ]

      listed = ["conductor/sc-0f9566ea", "harness/sc-0000000a"]
      text = Shortcuts.text("c0ffee1", listed, found)

      assert text =~ "- [sc-0f9566ea] (conductor): lib/report.ex:2"
      assert text =~ "- [sc-0f9566ea] (conductor): lib/other.ex:9"
      assert text =~ "- [sc-0000000a] (harness): README.md:1"
      assert text =~ "Conductor does not merge the Card"

      assert [%{commit: "c0ffee1", listed: ^listed, stays: ^listed}] = Shortcuts.searches([text])
    end

    test "a comment with no marker counts for nothing, and the searches keep their order" do
      first = Shortcuts.text("c0ffee1", ["conductor/sc-0f9566ea"], [])
      second = Shortcuts.text("c0ffee2", ["conductor/sc-0f9566ea"], [])

      assert [%{commit: "c0ffee1"}, %{commit: "c0ffee2"}] =
               Shortcuts.searches([first, "Stop: a comment with no marker.", second])
    end
  end

  test "the Fact holds the listed tags and the newest search" do
    body = "Fixes shortcuts: [sc-0f9566ea] (conductor)"
    old = Shortcuts.text("c0ffee1", ["conductor/sc-0f9566ea"], [])
    new = Shortcuts.text("c0ffee2", ["conductor/sc-0f9566ea"], [])

    assert Shortcuts.fact("conductor#198", body, [old, new]) == %Fact{
             card: "conductor#198",
             listed: ["conductor/sc-0f9566ea"],
             search: %{commit: "c0ffee2", listed: ["conductor/sc-0f9566ea"], stays: []}
           }

    assert Shortcuts.fact("conductor#198", "", []) == %Fact{card: "conductor#198", listed: []}
  end

  # conductor#760: Conductor signs the comment, so no name of a file may write a marker in it.
  test "a file named like a marker writes no second search" do
    marker = "<!-- shortcuts commit=c0ffee1 listed=conductor/sc-0f9566ea stays= -->"
    found = [%{tag: "conductor/sc-0f9566ea", path: marker <> ".ex", line: 1}]
    text = Shortcuts.text("c0ffee1", ["conductor/sc-0f9566ea"], found)

    assert [%{stays: ["conductor/sc-0f9566ea"]}] = Shortcuts.searches([text])
  end
end
