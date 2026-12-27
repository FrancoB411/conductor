defmodule Conductor.Core.CardSpecTest do
  # conductor#199: the syntactic rules of a Card's spec, which SpecValid reads (lib/conductor/core/card_spec.ex).
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Conductor.Core.CardSpec
  alias Conductor.Core.Facts
  alias Conductor.Core.Facts.Card
  alias Conductor.Core.Facts.Column
  alias Conductor.Core.Lifecycle
  alias Conductor.Core.Lifecycle.Checks.SpecValid
  alias Conductor.Test.CardText

  doctest CardSpec

  # The required section headings of the test Card's text, each of which the rules name when it is missing.
  @required [
    "Now We Can",
    "Why It Matters",
    "Story",
    "Success Criteria",
    "Audit",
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
             "no section ### Audit",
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

  # conductor#500 ends the old words of conductor#502: Conductor reads only `### Enforced Rules` and
  # `checked by review:`.
  test "SpecValid accepts only the section Enforced Rules, not its old heading Rules It Keeps (conductor#500)" do
    line = "A rule: `test/a_test.exs`."
    new = CardText.valid(put: %{"Enforced Rules" => "- " <> line})
    old = String.replace(new, "### Enforced Rules", "### Rules It Keeps")

    assert CardSpec.problems(new) == []
    assert CardSpec.enforced_rules(new) == [line]
    assert CardSpec.problems(old) == ["no section ### Enforced Rules"]
    assert CardSpec.enforced_rules(old) == []
  end

  test "only the marker checked by review names no check file, not its old form kept by review (conductor#500)" do
    line = "A rule: checked by review: `test/a_test.exs` cannot see it."
    assert CardSpec.by_review?(line)
    assert CardSpec.check_files(line) == []
    assert CardSpec.review_reason(line) == "`test/a_test.exs` cannot see it"
    assert CardSpec.review_mark?("Do it (checked by review: why).")

    old = "A rule: kept by review: `test/a_test.exs` cannot see it."
    refute CardSpec.by_review?(old)
    assert CardSpec.check_files(old) == ["test/a_test.exs"]
    assert CardSpec.review_reason(old) == nil
    refute CardSpec.review_mark?("Do it (kept by review: why).")

    refute CardSpec.by_review?("A rule: `test/a_test.exs`.")
    assert CardSpec.review_reason("A rule.") == nil
  end

  # Enforced Rules (conductor#500): "A Card names its Reuse answers before an Engineer starts".
  describe "A Card names its Reuse answers before an Engineer starts (conductor#500)" do
    @no_reuse "the Audit has no line that starts with Reuse: (the answers to the reuse rule)"

    defp audit(text), do: CardText.valid(put: %{"Audit" => text})

    test "an Audit with no Reuse line breaks the rule, and the problem names the Reuse line" do
      assert CardSpec.problems(audit("- **Gaps:** None.")) == [@no_reuse]
    end

    test "an Audit with a Reuse line passes, in each form a Card writes it" do
      for line <- [
            "- **Reuse:** None: the plan adds no new module, table, Command, Check, Cause or Stage.",
            "- **Reuse**: question 3 says yes: `lib/a.ex:1`.",
            "* Reuse: the reuse rule.",
            "Reuse: the reuse rule."
          ] do
        assert CardSpec.problems(audit("- **Gaps:** None.\n" <> line)) == [], line
      end
    end

    test "a Reuse line inside a code fence does not count" do
      assert CardSpec.problems(audit("```\n- **Reuse:** None.\n```\n- **Gaps:** None.")) == [
               @no_reuse
             ]

      assert CardSpec.problems(audit("  ```text\nReuse: None.\n  ```")) == [@no_reuse]
    end

    test "a Reuse line in another section does not count, and no Audit gives only the missing section" do
      text =
        CardText.valid(
          put: %{"Audit" => "- **Gaps:** None.", "Out of Scope" => "- **Reuse:** None."}
        )

      assert CardSpec.problems(text) == [@no_reuse]
      assert CardSpec.problems(CardText.valid(drop: "Audit")) == ["no section ### Audit"]
    end

    test "a word that only starts with Reuse is no Reuse line" do
      assert CardSpec.problems(audit("- Reused: nothing.\n- The Reuse: line is missing.")) == [
               @no_reuse
             ]
    end
  end

  # Enforced Rules (conductor#433): put_in_draft reads the text once, so SpecValid still reads each later text.
  test "SpecValid keeps a Card in Draft when its text breaks a rule after the move into Build (conductor#433)" do
    moved = Facts.put(%{}, %Column{card: "c#1", column: "Build"})
    good = Facts.put(moved, %Card{card: "c#1", body: CardText.valid()})
    assert {%{stage: :build}, saved} = Lifecycle.walk("c#1", good, %{})

    broken = Facts.put(good, %Card{card: "c#1", body: CardText.valid(drop: "Out of Scope")})

    assert {%{stage: :draft}, %{SpecValid => %{result: :fail}}} =
             Lifecycle.walk("c#1", broken, saved)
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
