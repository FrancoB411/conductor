defmodule Conductor.GenericPhrasingGuideTest do
  @moduledoc """
  guides/README.md states the generic-phrasing rule and its reason: Conductor is open source (conductor#157). AGENTS.md
  keeps only links (ADR 0030), so the rule lives in the guide. Unit level: the test reads the text of two files.
  """

  use ExUnit.Case, async: true

  @guide "guides/README.md"

  test "guides/README.md holds a section that states the generic-phrasing rule and its reason" do
    section = section(@guide, "## Write for any team")

    assert section =~ "open source"
    assert section =~ ~r/generic/i
    assert section =~ ~r/guides, docs and code comments/i
    assert section =~ ~r/names, hosts, people/i
  end

  test "the section obeys its own rule: it names no Dendral-specific host or name" do
    section = section(@guide, "## Write for any team")

    refute section =~ "127.0.0.1"
    refute section =~ ~r/dendral/i
  end

  test "AGENTS.md does not repeat the rule, so it still holds only links (ADR 0030)" do
    refute File.read!("AGENTS.md") =~ ~r/generic|open source/i
  end

  # The text of a guide from the heading to the next heading of the same level, or to the end.
  defp section(guide, heading) do
    text = File.read!(guide)
    assert text =~ heading, "#{guide} has no heading #{inspect(heading)}"

    [_, rest] = String.split(text, heading <> "\n", parts: 2)
    rest |> String.split(~r/^## /m, parts: 2) |> hd()
  end
end
