defmodule Conductor.DecisionLogTest do
  # conductor#6 (a copy of app-template#25): conductor keeps a decision log, and AGENTS.md links it in the list of files to read first.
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

  test "the read-first list of AGENTS.md links the decision log and the changing code guide" do
    links = read_first_links(File.read!("AGENTS.md"))

    assert @guide in links
    assert @changing_code in links
    assert Enum.all?(links, &File.regular?/1)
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

  # The link targets of the numbered list at the top of AGENTS.md, before its first heading.
  defp read_first_links(agents) do
    [top | _] = String.split(agents, ~r/^#/m, parts: 2)

    for line <- String.split(top, "\n"),
        line =~ ~r/^\d+\. /,
        [_, target] <- Regex.scan(~r/\]\(([^)#]+)\)/, line),
        do: target
  end
end
