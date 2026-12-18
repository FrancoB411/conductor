defmodule Conductor.Laws.LifecycleLawsTest do
  @moduledoc """
  The laws of the walk after a merge (conductor#514; guides/architecture/card-lifecycle.md, "A merged pull request ends
  the walk"), as properties over the Card states that the generators of conductor#408 make:

  - `MergedCardEndsItsEngineer`: once `DraftToBuild` passes, the walk of a merged Card gives Done with no fix, so its
    work is over (`Conductor.Core.Work.over/2`), and Conductor ends its Engineer at the merge.
  - `ShippedOnlyWarns`: in the Expand step of the Check `Shipped`, its result never keeps a Card out of Done. The walk of
    a merged Card is the same whatever the statuses of its merge commit are, and no walk stops at `Shipped`. Its Fail
    gives only the post of its result and one warning on the Card.
  """

  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Conductor.Core.CommandPicker
  alias Conductor.Core.Events
  alias Conductor.Core.Events.ChecksRan
  alias Conductor.Core.Facts
  alias Conductor.Core.Lifecycle
  alias Conductor.Core.Lifecycle.Checks.Shipped
  alias Conductor.Core.Work
  alias Conductor.Test.CoreGenerators

  #   Rule: A merged Card ends its Engineer
  #     Given any Card state whose pull request is merged
  #     When the walk passes DraftToBuild
  #     Then the Card is Done with no fix, and its work is over
  property "MergedCardEndsItsEngineer: a merged Card past DraftToBuild is Done, and its work is over" do
    check all(
            {card, facts, saved} <- CoreGenerators.history(),
            merge <- CoreGenerators.merge_fields(),
            max_runs: 2_000
          ) do
      facts = merged(facts, merge)
      {walk, _results} = Lifecycle.walk(card, facts, saved)

      if walk.stage != :draft do
        assert %{stage: :done, fix: nil} = walk
        assert Work.over(facts, walk) == :done
      end
    end
  end

  #   Rule: Shipped only warns in the Expand step
  #     Given any Card state whose pull request is merged, with any statuses on its merge commit
  #     When the walk runs Shipped
  #     Then the walk is the one of a Card with no smoke test, and no walk stops at Shipped
  property "ShippedOnlyWarns: the statuses of the merge commit never change the walk of a Card" do
    check all(
            {card, facts, saved} <- CoreGenerators.history(),
            merge <- CoreGenerators.merge_fields(),
            max_runs: 2_000
          ) do
      {walk, results} = Lifecycle.walk(card, facts, saved)
      refute match?(%{check: Shipped}, walk), "the walk stopped at Shipped: #{inspect(walk)}"

      if facts[:pull_request] && facts.pull_request.merged do
        {red, red_results} = Lifecycle.walk(card, merged(facts, merge), saved)
        {plain, _results} = Lifecycle.walk(card, Map.delete(facts, :smoke), saved)

        assert red == plain
        assert walk == plain

        if red.stage == :done,
          do: assert(Lifecycle.shipped(facts, results) in [:pass, :fail, :wait]),
          else: assert(red_results[Shipped] == saved[Shipped])
      end
    end
  end

  #   Rule: A failed Shipped gives only a warning
  #     Given any merged Card state whose Shipped fails on its merge commit
  #     When the CommandPicker picks the Commands of the Checks it ran
  #     Then it posts the result and writes one warning on the Card, and picks no other Command
  property "ShippedOnlyWarns: a failed Shipped posts its result and one warning, and nothing else" do
    check all(
            {card, facts, saved} <- CoreGenerators.history(),
            failed <- member_of([[], ["verify-app"]]),
            max_runs: 1_000
          ) do
      red = %{merge_commit: "merge-1", merge_ci: "failure", merge_failed: failed}

      facts =
        facts
        |> merged(red)
        |> Facts.put(%Conductor.Core.Facts.Card{card: card, body: smoke_text()})

      {walk, results} = Lifecycle.walk(card, facts, saved)

      if walk.stage == :done do
        assert Lifecycle.shipped(facts, results) == :fail

        assert [%ChecksRan{warning: warning} = event] =
                 Events.of_checks(card, {%{}, %{}}, {facts, results})

        assert warning =~ "merge-1"
        for name <- failed, do: assert(warning =~ name)

        assert [:post_checks, :report_change] ==
                 for(command <- CommandPicker.post(event), do: command.command)
      end
    end
  end

  # `facts` with a merged pull request, with the merge commit and its statuses of `merge`; a Card with no pull request
  # gets one.
  defp merged(facts, merge) do
    pull_request =
      facts[:pull_request] ||
        %Conductor.Core.Facts.PullRequest{card: CoreGenerators.card(), number: 1}

    Facts.put(facts, struct!(pull_request, Map.put(merge, :merged, true)))
  end

  defp smoke_text,
    do: Conductor.Test.CardText.valid(put: %{"Success Criteria" => "- It runs live. Test: smoke"})
end
