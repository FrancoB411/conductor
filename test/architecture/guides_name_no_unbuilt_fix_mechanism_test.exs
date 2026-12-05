defmodule Conductor.Architecture.GuidesNameNoUnbuiltFixMechanismTest do
  @moduledoc """
  The guides name no unbuilt fix mechanism (conductor#194). An agent that reads the "fix tried" markers, the
  MarkerWriter, an Iteration budget, Out of budget or Escalate builds a second retry mechanism. The Owner's review
  proves the wording of the one fix rule in Card Lifecycle section 4; this test proves only that the removed terms
  stay out.
  """

  use ExUnit.Case, async: true

  @removed_terms [
    {"\"fix tried\"", ~r/fix tried/i},
    {"MarkerWriter", ~r/MarkerWriter/},
    {"Iteration budget", ~r/Iteration budget/i},
    {"Out of budget", ~r/Out of budget/i},
    {"Escalate", ~r/\bEscalat/},
    {"Hand list", ~r/Hand list/i},
    {"Trace", ~r/\bTraces?\b/}
  ]

  test "no guide names a removed fix term" do
    for path <- Path.wildcard("guides/**/*.md"), {term, pattern} <- @removed_terms do
      refute File.read!(path) =~ pattern, "#{path} names #{term}"
    end
  end
end
