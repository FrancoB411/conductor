defmodule Conductor.Core.LifecycleLawsTest do
  @moduledoc """
  Three laws of the walk, for any Facts (conductor#411; docs/laws/core.md, section 1.1): the saved results of earlier
  walks never change the result, the order of one Fact of each kind does not matter, and a better Fact on the same head
  never lowers the Stage. Each property draws from the generators of conductor#408 (`Conductor.Test.CoreGenerators`).
  """

  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Conductor.Core.Facts
  alias Conductor.Core.Facts.Blockers
  alias Conductor.Core.Facts.Card
  alias Conductor.Core.Facts.CodeReview
  alias Conductor.Core.Facts.Column
  alias Conductor.Core.Facts.PullRequest
  alias Conductor.Core.Lifecycle
  alias Conductor.Test.CoreGenerators

  # The order of the Stages: a later Stage ranks higher.
  @rank %{draft: 0, build: 1, review: 2, done: 3}

  # The Facts that make a Card better on the same head (`improve/2`).
  @better [:ci_success, :review_passed, :blocker_closed, :reversible, :build]

  # Laws 1.1.1 and 1.1.2 of docs/laws/core.md.
  #
  #   Scenario: History never changes the result
  #     Given any Facts, and any saved results of earlier walks
  #     When the Lifecycle walks the Facts with those results, and again with no saved results
  #     Then both walks give the same Stage and fix
  property "Laws 1.1.1 and 1.1.2: the walk with the saved results of earlier walks equals the walk with none" do
    check all({card, facts, saved} <- CoreGenerators.history(), max_runs: 1_000) do
      {fresh, results} = Lifecycle.walk(card, facts, %{})

      # Law 1.1.1: the same Facts and saved results give the same walk.
      assert Lifecycle.walk(card, facts, saved) == Lifecycle.walk(card, facts, saved)

      # Law 1.1.2: the saved results of earlier walks change neither the Stage nor the fix.
      assert card |> Lifecycle.walk(facts, saved) |> elem(0) == fresh

      # Law 1.1.2: the walk's own results give the same walk again.
      assert Lifecycle.walk(card, facts, results) == {fresh, results}
    end
  end

  #   Scenario: The order of different Facts does not matter
  #     Given one Fact of each kind
  #     When Facts.put/2 folds them in any order
  #     Then the walk gives the same result
  property "Facts.put/2 folds one Fact of each kind in any order to the same walk" do
    check all(
            kinds <- one_of_each_kind(),
            keys <- list_of(integer(), length: length(kinds))
          ) do
      # A stable sort by random keys: any order of the kinds.
      shuffled = keys |> Enum.zip(kinds) |> Enum.sort_by(&elem(&1, 0)) |> Enum.map(&elem(&1, 1))

      assert record(shuffled) == record(kinds)
    end
  end

  #   Scenario: A better Fact on the same head never lowers the Stage
  #     Given any Facts, and the same Facts improved on the same head: CI nil or pending becomes success, a passed
  #       review of the head is added, a blocker closes, the Irreversible label goes, or the column moves from Draft
  #       into Build
  #     When the Lifecycle walks both
  #     Then the Stage of the improved Facts ranks the same or later
  property "a better Fact on the same head gives the same Stage or a later one" do
    check all(
            {card, facts, saved} <- CoreGenerators.history(),
            better = for(better <- @better, improve(better, facts), do: better),
            better != [],
            better <- member_of(better),
            fact = improve(better, facts),
            max_runs: 1_000
          ) do
      {before, saved} = Lifecycle.walk(card, facts, saved)
      {later, _results} = Lifecycle.walk(card, Facts.put(facts, fact), saved)

      assert @rank[later.stage] >= @rank[before.stage],
             "#{better} lowered the Stage from #{before.stage} to #{later.stage}"
    end
  end

  # The generator reaches each better Fact, so the property above tests each one, not only its absence.
  test "each better Fact applies to some generated Facts" do
    facts = for {_card, facts, _saved} <- Enum.take(CoreGenerators.history(), 2_000), do: facts

    for better <- @better do
      assert Enum.any?(facts, &improve(better, &1)), "no generated Facts allow #{better}"
    end
  end

  # One Fact of each kind that the Checks of the walk read, in the order the Sensors send them.
  defp one_of_each_kind do
    fixed_list([
      CoreGenerators.blockers(),
      CoreGenerators.card_fact(),
      CoreGenerators.column(),
      CoreGenerators.pull_request(),
      CoreGenerators.required_checks(),
      CoreGenerators.code_review(),
      CoreGenerators.run_again()
    ])
  end

  # The walk after the StateKeeper records `facts` in turn, and walks after each, with the saved results of the walk
  # before.
  defp record(facts) do
    card = CoreGenerators.card()

    {facts, saved} =
      Enum.reduce(facts, {%{}, %{}}, fn fact, {facts, saved} ->
        facts = Facts.put(facts, fact)
        {_walk, saved} = Lifecycle.walk(card, facts, saved)
        {facts, saved}
      end)

    card |> Lifecycle.walk(facts, saved) |> elem(0)
  end

  # The Fact that makes `facts` better on the same head, or nil when it does not apply to them.
  defp improve(:ci_success, %{pull_request: %PullRequest{head: head, ci: ci} = pull_request})
       when is_binary(head) and ci in [nil, "pending"],
       do: %{pull_request | ci: "success", ci_commit: head}

  defp improve(:review_passed, %{pull_request: %PullRequest{head: head}})
       when is_binary(head),
       do: %CodeReview{card: CoreGenerators.card(), commit: head, round: 1, verdict: "pass"}

  # One blocker closes, and the others stay open.
  defp improve(:blocker_closed, %{blockers: [_closed | open]}),
    do: %Blockers{card: CoreGenerators.card(), open: open}

  defp improve(:reversible, %{card: %Card{labels: labels} = card}) do
    if Card.irreversible?(labels),
      do: %{card | labels: labels -- ["change/irreversible"]}
  end

  defp improve(:build, %{column: "Draft"}),
    do: %Column{card: CoreGenerators.card(), column: "Build"}

  defp improve(_better, _facts), do: nil
end
