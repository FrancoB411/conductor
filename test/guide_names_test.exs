defmodule Conductor.GuideNamesTest do
  @moduledoc """
  The guides state the Clock's rule, keep the evaluation of the Poller's library in a decision record, and name
  each Card in the form "card <number>: <Title>" (conductor#217). Unit level: the test reads the structure of the files,
  its headings, links and name forms, and leaves the wording of each guide to the Owner's review.
  """

  use ExUnit.Case, async: true

  @loop "guides/architecture/loop-and-state.md"

  # conductor#219: a guide links no single record, so the guide states the Clock's rule and the log lists its record.
  test "loop-and-state.md states the rule of the Clock, and the decision log lists its record" do
    assert File.read!(@loop) =~ "No other Actor reads the system clock"
    assert File.read!("docs/decisions/README.md") =~ "0034-tool-policy-build.md"
  end

  test "the evaluation of the Poller's library is a decision record that the decision log lists, not a guide section" do
    [record] = Path.wildcard("docs/decisions/*-poller-library.md")

    refute headings(@loop) |> Enum.any?(&(&1 =~ ~r/library/i)),
           "loop-and-state.md has no section on the library"

    assert File.read!("docs/decisions/README.md") =~ Path.basename(record),
           "the decision log lists #{record}"
  end

  test ~s(ROADMAP.md and tool-policy.md name card 121 in the form "card 121: <Title>", and write no roadmap card number) do
    for file <- ["ROADMAP.md", "guides/architecture/tool-policy.md"] do
      text = File.read!(file)

      assert text =~ ~r/\[card 121: [^\]]+\]\([^)]*\/issues\/121\)/,
             "#{file} names card 121 by its title and links it"

      refute text =~ ~r/\bCard \d+(\.\d+)?\b/, "#{file} writes a roadmap card number"
    end
  end

  defp headings(file),
    do: for(line <- file |> File.read!() |> String.split("\n"), line =~ ~r/^#+ /, do: line)
end
