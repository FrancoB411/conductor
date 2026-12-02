defmodule Conductor.ToolPolicyGuideTest do
  # conductor#11: the guide of the tool policy holds its five parts, in this order. Heading checks only, no wording
  # match, so the text may improve.
  use ExUnit.Case, async: true

  @guide "guides/architecture/tool-policy.md"

  test "the guide of the tool policy holds its five headings in order" do
    headings =
      for line <- String.split(File.read!(@guide), "\n"),
          [_, heading] <- [Regex.run(~r/^## \d+\. (.+)\z/, line)],
          do: heading

    assert headings == [
             "The Rule",
             "The Adapter",
             "The Hook",
             "The Owner's Override",
             "The Events"
           ]
  end
end
