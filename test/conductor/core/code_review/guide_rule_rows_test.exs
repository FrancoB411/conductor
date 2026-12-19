defmodule Conductor.Core.CodeReview.GuideRuleRowsTest do
  @moduledoc """
  The RULE rows that Conductor's own guides give the code review (conductor#529): one for each section whose principle
  a diff can break, and none for a rule that a build check keeps. It reads `guides/` of this commit, the text that the
  ReviewCode Command reads at master once the commit merges.
  """
  use ExUnit.Case, async: true

  alias Conductor.Core.CodeReview.Checklist

  @marked ~w(
    README.md#write-for-any-team
    ubiquitous-language.md#purpose-and-goals
    ubiquitous-language.md#rules
    architecture/boundary.md#purpose-and-goals
    architecture/capacity.md#purpose-and-goals
    architecture/card-lifecycle.md#1-purpose-and-goals
    architecture/card-lifecycle.md#2-stages
    architecture/card-lifecycle.md#4-fixes
    architecture/changing-code.md#purpose-and-goals
    architecture/changing-code.md#when-conductor-needs-two-cards
    architecture/changing-code.md#choosing-the-check-tool-at-the-boundary
    architecture/loop-and-state.md#1-purpose-and-goals
    architecture/loop-and-state.md#2-the-one-way-signal-loop
    architecture/loop-and-state.md#5-events-checks-and-commands
    architecture/modules.md#purpose-and-goals
    architecture/tool-policy.md#purpose-and-goals
    architecture/validation-and-review.md#7-testing-rules-for-ai-steps
  )

  # Sections whose one mark named a build check: the mark names that check now, so the section gives no row.
  @kept ~w(
    architecture/loop-and-state.md#3-sensors
    architecture/modules.md#6-conductorruntime-libconductorruntime
    architecture/changing-code.md#how-conductor-keeps-the-code-simple
  )

  setup do
    guides = for path <- Path.wildcard("guides/**/*.md"), do: {path, File.read!(path)}
    %{keys: for(%{key: key} <- Checklist.rules(guides), do: key)}
  end

  test "each of the 17 sections of conductor#529 gives a RULE row", %{keys: keys} do
    assert length(@marked) == 17
    assert Enum.reject(@marked, &("RULE guides/#{&1}" in keys)) == []
  end

  test "a section whose rule a build check keeps gives no RULE row", %{keys: keys} do
    assert Enum.filter(@kept, &("RULE guides/#{&1}" in keys)) == []
  end

  test "the one rule of the checks of simple code that no build check keeps has a row of its own",
       %{keys: keys} do
    assert "RULE guides/architecture/changing-code.md#a-module-named-for-its-list" in keys
  end

  test "the rule of the term list is in the rules section, not in the term list" do
    text = File.read!("guides/ubiquitous-language.md")
    [rules, terms] = String.split(text, "## Ubiquitous Language Terms")
    assert rules =~ ~s(Never use "query" alone for an Ecto query.)
    refute terms =~ ~s(Never use "query" alone)
  end
end
