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

  # The link targets of the numbered list at the top of AGENTS.md, before its first heading.
  defp read_first_links(agents) do
    [top | _] = String.split(agents, ~r/^#/m, parts: 2)

    for line <- String.split(top, "\n"),
        line =~ ~r/^\d+\. /,
        [_, target] <- Regex.scan(~r/\]\(([^)#]+)\)/, line),
        do: target
  end
end
