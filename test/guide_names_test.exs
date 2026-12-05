defmodule Conductor.GuideNamesTest do
  @moduledoc """
  The guides describe the Clock as it runs, keep the evaluation of the Poller's library in a decision record, and name
  each Card as "card <number>: <Title>" (conductor#217). Unit level: the test reads the text of the files.
  """

  use ExUnit.Case, async: true

  @loop "guides/architecture/loop-and-state.md"

  test "loop-and-state.md describes one Clock Fact at the end of each Poller pass, and no read each second" do
    text = File.read!(@loop)

    assert text =~ "at the end of each Poller pass"
    assert text =~ "`Clock` Fact"
    refute text =~ ~r/each second|once each second/i
  end

  test "the evaluation of the Poller's library lives in a decision record, not in loop-and-state.md" do
    text = File.read!(@loop)

    refute text =~ "Saša Jurić"
    refute text =~ "`:on_overlap`"

    [record] = Path.wildcard("docs/decisions/*-poller-library.md")

    record_text = File.read!(record)
    assert record_text =~ "`Periodic`"
    assert record_text =~ "`:on_overlap`"
    assert text =~ Path.basename(record)
  end

  test ~s(ROADMAP.md and tool-policy.md name card 121 as "card 121: <Title>", and write no roadmap card number) do
    for file <- ["ROADMAP.md", "guides/architecture/tool-policy.md"] do
      text = File.read!(file)

      assert text =~ "card 121: Conductor knows from the Engineer's hooks",
             "#{file} names card 121 by its title"

      refute text =~ ~r/\bCard \d+(\.\d+)?\b/, "#{file} writes a roadmap card number"
    end
  end
end
