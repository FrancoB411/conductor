defmodule Conductor.GuidesStartTest do
  # conductor#55: the start hook (scripts/guides-start.sh) fetches dendral/guides into a cache, and Conductor keeps no
  # copy of its guides. A local git repo stands in for dendral/guides (test/support/shared_guides.ex).
  use ExUnit.Case, async: true

  alias Conductor.SharedGuides

  @moduletag :tmp_dir

  @guides %{
    "communication-style-guide.md" => "Write short sentences.\n",
    "card-writing-guide.md" => "Write a Story.\n",
    "testing.md" => "Test first.\n"
  }

  test "one: the hook prints the two guides in full and names the path of each other guide", %{
    tmp_dir: tmp
  } do
    cache = Path.join(tmp, "cache")
    assert {out, 0} = SharedGuides.start_hook(SharedGuides.origin(tmp, @guides), cache)

    assert out =~ "Write short sentences."
    assert out =~ "Write a Story."
    refute out =~ "Test first."
    assert out =~ "- " <> Path.join(cache, "testing.md")
  end

  test "zero: with no cache and no reachable repo, the hook names the repo and lets the session start",
       %{tmp_dir: tmp} do
    assert {out, 0} = SharedGuides.start_hook(Path.join(tmp, "none.git"), Path.join(tmp, "cache"))
    assert out =~ "Not read: dendral/guides"
    assert String.split(out, "\n", trim: true) |> length() == 1
  end

  test "exception: with an unreachable repo, the hook prints the guides of the last fetch", %{
    tmp_dir: tmp
  } do
    origin = SharedGuides.origin(tmp, @guides)
    cache = Path.join(tmp, "cache")
    assert {_, 0} = SharedGuides.start_hook(origin, cache)
    File.rm_rf!(origin)

    assert {out, 0} = SharedGuides.start_hook(origin, cache)
    assert out =~ "Not fetched: dendral/guides"
    assert out =~ "Write short sentences."
  end

  test "interface: a guide missing from master gets one line, not an error", %{tmp_dir: tmp} do
    origin = SharedGuides.origin(tmp, Map.delete(@guides, "card-writing-guide.md"))
    assert {out, 0} = SharedGuides.start_hook(origin, Path.join(tmp, "cache"))
    assert out =~ "Not in dendral/guides master: card-writing-guide.md."
  end

  test "Conductor keeps no copy of a guide of dendral/guides" do
    assert SharedGuides.copies(".") == []
  end

  test "the copy check finds a copy", %{tmp_dir: tmp} do
    File.mkdir_p!(Path.join(tmp, "docs"))
    File.write!(Path.join(tmp, "docs/goals.md"), "")
    File.write!(Path.join(tmp, "engineering-guidelines.md"), "")
    assert Enum.sort(SharedGuides.copies(tmp)) == ["docs/goals.md", "engineering-guidelines.md"]
  end
end
