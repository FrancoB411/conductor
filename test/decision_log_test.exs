defmodule Conductor.DecisionLogTest do
  # conductor#6 (a copy of app-template#25): conductor keeps a decision log, and AGENTS.md links it.
  # File and link checks only, no wording match, so the text may improve.
  use ExUnit.Case, async: true

  @guide "docs/decisions/README.md"
  @changing_code "guides/architecture/changing-code.md"
  @review_guide "guides/architecture/validation-and-review.md"

  test "the guide of the decision log exists" do
    assert File.regular?(@guide)
  end

  test "the guide of validation and review exists, with its Design Review section" do
    assert File.regular?(@review_guide)
    assert "## 4. Design Review" in String.split(File.read!(@review_guide), "\n")
  end

  # conductor#55: AGENTS.md holds links only, in tables; a link anywhere in it counts.
  test "AGENTS.md links the decision log and the changing code guide" do
    links = for [_, target] <- Regex.scan(~r/\]\(([^)#]+)\)/, File.read!("AGENTS.md")), do: target

    assert @guide in links
    assert @changing_code in links
    assert File.regular?(@guide) and File.regular?(@changing_code)
  end

  # conductor#219: a record needs an Owner's decision or a rejected alternative; a build choice goes in the moduledoc.
  test "the log states when to write a record, and where a build choice goes instead" do
    section =
      @guide
      |> File.read!()
      |> String.split(~r/^## /m)
      |> Enum.find(&String.starts_with?(&1, "When to Write a Record"))

    assert section, "the log has a section \"When to Write a Record\""
    assert section =~ "Owner"
    assert section =~ "alternative"
    assert section =~ "moduledoc"
  end

  # conductor#219: a guide states its current rule in its own text, so it never sends the reader to one record, by a
  # link or by the record's number or file name. The one link to the log is the guide test of conductor#219.
  test "no guide names a single decision record" do
    named =
      for guide <- Path.wildcard("guides/**/*.md"),
          {line, n} <- Enum.with_index(String.split(File.read!(guide), "\n"), 1),
          line =~ ~r/\b(ADR|[Dd]ecision|[Rr]ecord)s? \d{4}\b|\d{4}-[a-z-]+\.md|\d{14}-[a-z-]+/,
          do: "#{guide}:#{n}"

    assert named == []
  end

  # conductor#12: one record says why every Command and Query takes a Scope first and asks a LetMe policy.
  test "one record names the Scope and Authorizer decision, its context and the alternatives" do
    records =
      for file <- Path.wildcard("docs/decisions/[0-9][0-9][0-9][0-9]-*.md"),
          text = File.read!(file),
          text =~ "Conductor.Scope" and text =~ "LetMe",
          do: text

    assert [record] = records
    assert record =~ "## Context"
    assert record =~ "## Alternatives"
  end

  # conductor#11: one record says why the tool policy and the Owner's override are rules of the Authorizer policy.
  test "one record names the tool policy, its override, its context and the alternatives" do
    records =
      for file <- Path.wildcard("docs/decisions/[0-9][0-9][0-9][0-9]-*.md"),
          text = File.read!(file),
          text =~ ~r/tool policy/i and text =~ ~r/override/i,
          do: text

    assert [record] = records
    assert record =~ "## Context"
    assert record =~ "## Alternatives"
  end

  # conductor#53: one record states the Owner's rule on Stops: record first, and no new blocking check without data.
  test "one record states that everything that stops a Card is a bug, and that Conductor records each Stop first" do
    records =
      for file <- Path.wildcard("docs/decisions/[0-9][0-9][0-9][0-9]-*.md"),
          text = File.read!(file),
          text =~ "Everything that stops a Card is a bug",
          do: text

    assert [record] = records
    assert record =~ "No new blocking check comes from a Stop without data"
    assert record =~ "## Context"
    assert record =~ "## Alternatives"
  end

  # conductor#49: one record states the rule that a Command tries to pass its failed Check, and lists the refusals of
  # the Card's audit, each with who fixes it; the log links it, and the Card Lifecycle guide states the rule.
  test "the record of conductor#49 states the rule and lists each refusal of the audit" do
    name = "20261205235729-commands-try-to-pass-their-checks.md"
    record = File.read!(Path.join("docs/decisions", name))

    assert record =~ "tries to make the Check pass"
    assert record =~ "only for a decision that a person must make"

    for refusal <-
          ~w(MovedIntoBuild CIGreen MergePullRequest StartEngineer MoveCard ObanUniqueJob),
        do: assert(record =~ "`#{refusal}`", "the record lists the refusals of #{refusal}")

    assert record =~ "Known fix"
    assert record =~ "A person decides"
    assert File.read!(@guide) =~ "(#{name})"

    assert File.read!("guides/architecture/card-lifecycle.md") =~
             "only for a decision that a person must make"
  end
end
