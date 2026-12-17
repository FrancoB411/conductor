defmodule Conductor.Core.CardSpecTest do
  # conductor#199: the syntactic rules of a Card's spec, which SpecValid reads (lib/conductor/core/card_spec.ex).
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Conductor.Core.CardSpec
  alias Conductor.Test.CardText

  doctest CardSpec

  # The required section headings of the test Card's text, each of which the rules name when it is missing.
  @required [
    "Now We Can",
    "Why It Matters",
    "Story",
    "Success Criteria",
    "Enforced Rules",
    "Implementation Plan",
    "Out of Scope"
  ]

  defp story(lines), do: CardText.valid(story: Enum.join(lines, "\n") <> "\n")

  test "Zero: a Card with each required section and a well-formed Story breaks no rule" do
    assert CardSpec.problems(CardText.valid()) == []
  end

  test "Zero: an empty text breaks each section rule, and no Story rule" do
    assert CardSpec.problems("") == [
             "no section ### Now We Can or ### What It Removes",
             "no section ### Why It Matters",
             "no section ### Story",
             "no section ### Success Criteria",
             "no section ### Enforced Rules",
             "no section ### Implementation Plan",
             "no section ### Out of Scope"
           ]
  end

  property "each required section missing in turn gives one problem that names it" do
    check all(section <- member_of(@required)) do
      problems = CardSpec.problems(CardText.valid(drop: section))
      assert [problem] = problems
      assert problem =~ "### " <> section
    end
  end

  test "a cleanup Card's What It Removes counts as Now We Can" do
    text = String.replace(CardText.valid(), "### Now We Can", "### What It Removes")
    assert CardSpec.problems(text) == []
  end

  # Enforced Rules (conductor#502): "SpecValid accepts the section Enforced Rules or the section Rules It Keeps".
  # The old heading counts until conductor#500 removes it, and no problem names it.
  test "SpecValid accepts the section Enforced Rules or the section Rules It Keeps (conductor#502)" do
    line = "A rule: `test/a_test.exs`."
    new = CardText.valid(put: %{"Enforced Rules" => "- " <> line})
    old = String.replace(new, "### Enforced Rules", "### Rules It Keeps")

    for text <- [new, old] do
      assert CardSpec.problems(text) == []
      assert CardSpec.enforced_rules(text) == [line]
    end

    assert CardSpec.problems(CardText.valid(drop: "Enforced Rules")) == [
             "no section ### Enforced Rules"
           ]
  end

  test "the marker checked by review, or its old form kept by review, names no check file (conductor#502)" do
    for marker <- ["checked by review:", "Kept by review:"] do
      line = "A rule: #{marker} `test/a_test.exs` cannot see it."
      assert CardSpec.by_review?(line)
      assert CardSpec.check_files(line) == []
      assert CardSpec.review_reason(line) == "`test/a_test.exs` cannot see it"
      assert CardSpec.review_mark?("Do it (#{marker} why).")
    end

    refute CardSpec.by_review?("A rule: `test/a_test.exs`.")
    assert CardSpec.review_reason("A rule.") == nil
  end

  test "Interfaces: a heading inside a code fence is no section, and Windows line ends read as plain ones" do
    fenced = String.replace(CardText.valid(), "### Out of Scope", "```\n### Out of Scope\n```")
    assert CardSpec.problems(fenced) == ["no section ### Out of Scope"]

    assert CardSpec.problems(String.replace(CardText.valid(), "\n", "\r\n")) == []
  end

  describe "the Story" do
    test "a Scenario with no Then step names the Scenario and the step" do
      lines = ["Feature: F", "  Scenario: One", "    Given a", "    When b"]
      assert CardSpec.problems(story(lines)) == [~s(Scenario "One" has no Then step)]
    end

    test "a Scenario that starts with When, or with no Given, names each missing step" do
      lines = ["Feature: F", "  Scenario: One", "    When b", "    Then c"]
      assert CardSpec.problems(story(lines)) == [~s(Scenario "One" has no Given step)]
    end

    test "the Background's Given counts in each Scenario, and And counts as the step before it" do
      lines = [
        "Feature: F",
        "  Background:",
        "    Given a",
        "  Scenario: One",
        "    When b",
        "    Then c",
        "    And d"
      ]

      assert CardSpec.problems(story(lines)) == []

      lines = ["Feature: F", "  Scenario: One", "    Given a", "    And b", "    Then c"]
      assert CardSpec.problems(story(lines)) == [~s(Scenario "One" has no When step)]
    end

    test "Many: each broken Scenario gives its own problem" do
      lines = [
        "Feature: F",
        "  Scenario: One",
        "    Given a",
        "  Scenario: Two",
        "    Given a",
        "    When b",
        "    Then c"
      ]

      assert CardSpec.problems(story(lines)) == [
               ~s(Scenario "One" has no When step),
               ~s(Scenario "One" has no Then step)
             ]
    end

    test "Exceptions: no gherkin block, no Feature line, no Scenario, or a line Gherkin cannot read" do
      no_block = String.replace(CardText.valid(), "```gherkin", "```")
      assert CardSpec.problems(no_block) == ["the Story has no gherkin block"]

      assert CardSpec.problems(story([""])) == ["the Story has no Feature line"]

      assert CardSpec.problems(story(["Feature: F", "  As the Owner"])) == [
               "the Story has no Scenario"
             ]

      lines = [
        "Not gherkin",
        "Feature: F",
        "  Scenario: One",
        "    Given a",
        "    When b",
        "    Then c"
      ]

      assert ["the Story does not parse: " <> why] = CardSpec.problems(story(lines))
      assert why =~ "Not gherkin"
    end
  end
end
