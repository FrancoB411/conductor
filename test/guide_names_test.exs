defmodule Conductor.GuideNamesTest do
  @moduledoc """
  The guides link the Clock to its decision, keep the evaluation of the Poller's library in a decision record, and name
  each Card in the form "card <number>: <Title>" (conductor#217). Unit level: the test reads the structure of the files,
  its headings, links and name forms, and leaves the wording of each guide to the Owner's review.
  """

  use ExUnit.Case, async: true

  @loop "guides/architecture/loop-and-state.md"

  test "loop-and-state.md links the Clock to ADR 0034, and the link reaches the file" do
    targets = link_targets(@loop)

    assert Enum.any?(targets, &(&1 =~ "0034-")), "loop-and-state.md links ADR 0034"
    for target <- targets, target =~ "0034-", do: assert(File.exists?(resolve(@loop, target)))
  end

  test "the evaluation of the Poller's library is a decision record that loop-and-state.md links, not a guide section" do
    [record] = Path.wildcard("docs/decisions/*-poller-library.md")

    refute headings(@loop) |> Enum.any?(&(&1 =~ ~r/library/i)),
           "loop-and-state.md has no section on the library"

    assert @loop |> link_targets() |> Enum.map(&resolve(@loop, &1)) |> Enum.member?(record),
           "loop-and-state.md links #{record}"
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

  defp link_targets(file) do
    for [_, target] <- Regex.scan(~r/\]\(([^)#\s]+)(#[^)]*)?\)/, File.read!(file)),
        not (target =~ "://"),
        do: target
  end

  defp resolve(file, target),
    do: file |> Path.dirname() |> Path.join(target) |> Path.expand() |> Path.relative_to_cwd()
end
