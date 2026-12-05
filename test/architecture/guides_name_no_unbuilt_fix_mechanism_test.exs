defmodule Conductor.Architecture.GuidesNameNoUnbuiltFixMechanismTest do
  @moduledoc """
  The guides state one fix rule and name no unbuilt fix mechanism (conductor#194): a fix Command runs once for each
  new input, and a Card that does not move past its Time budget is a Delay. An agent that reads the "fix tried"
  markers, the MarkerWriter, an Iteration budget, Out of budget or Escalate builds a second retry mechanism.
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

  test "Card Lifecycle states the one fix rule" do
    guide = File.read!("guides/architecture/card-lifecycle.md")

    assert guide =~ "A fix Command runs once for each new input (its fingerprint)."

    assert guide =~
             "When a Card does not move past its Time budget, it is a Delay, and the Owner acts."
  end
end
