defmodule Conductor.ToolPolicyGuideTest do
  # conductor#11: the guide of the tool policy holds its parts, in this order; conductor#222 added the sixth. Heading
  # checks only, no wording match, so the text may improve. conductor#72 built the policy, so the guide no longer says
  # that nothing is built.
  use ExUnit.Case, async: true

  @guide "guides/architecture/tool-policy.md"

  test "the guide of the tool policy holds its six headings in order" do
    headings =
      for line <- String.split(File.read!(@guide), "\n"),
          [_, heading] <- [Regex.run(~r/^## \d+\. (.+)\z/, line)],
          do: heading

    assert headings == [
             "The Rule",
             "The Adapter",
             "The Hook",
             "The Owner's Override",
             "The Events",
             "The Guard of the AI Coding Tool"
           ]
  end

  test "the guide no longer says that nothing of the tool policy is built (conductor#72)" do
    refute File.read!(@guide) =~ "Nothing here is built yet"
  end
end
