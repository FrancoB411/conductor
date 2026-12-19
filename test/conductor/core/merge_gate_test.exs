defmodule Conductor.Core.MergeGateTest do
  @moduledoc """
  The merge gate, as a written spec over raw Facts (conductor#408): for any Facts and any earlier history, the walk
  names the merge only when the Owner approved the Card and its newest commit passed CI, every required check and the
  code review.

  The spec below is a list written by hand. It reads the raw Facts and no Check, so a Check that someone deletes from
  `ReviewToDone` or `BuildToReview` fails this test, where a spec built from `checks/0` would follow the deletion.
  """

  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Conductor.Core.Facts
  alias Conductor.Core.Facts.Card
  alias Conductor.Core.Facts.PullRequest
  alias Conductor.Core.Lifecycle
  alias Conductor.Core.Lifecycle.Checks.CommitMatches
  alias Conductor.Core.Lifecycle.Checks.RequiredChecksReported
  alias Conductor.Test.CoreGenerators

  # The gate of the merge, one named condition each (ADR 0024 items 2-3; guides/architecture/card-lifecycle.md). The
  # Owner's move into Build approves the merge of a reversible Card: a Card on the Board, not in Draft, whose text
  # Conductor read is approved. `Conductor.Core.Approval` alone decides it, and `MovedIntoBuild` reads its approval
  # (conductor#560).
  defp gate(facts) do
    [
      moved_into_build: facts[:column] not in [nil, "Draft"] and match?(%Card{}, facts[:card]),
      reversible: reversible?(facts),
      open_and_not_merged: open?(facts[:pull_request]),
      ci_green_on_head: ci_green?(facts[:pull_request]),
      required_checks_on_head: required_checks_reported?(facts),
      review_passed_on_head: review_passed?(facts),
      no_open_blocker: facts[:blockers] in [nil, []]
    ]
  end

  defp reversible?(%{card: %Card{labels: labels}}), do: not Card.irreversible?(labels)
  defp reversible?(_facts), do: false

  defp open?(%PullRequest{number: number, merged: false}) when is_integer(number), do: true
  defp open?(_pull_request), do: false

  defp ci_green?(%PullRequest{head: head, ci: "success", ci_commit: head}) when is_binary(head),
    do: true

  defp ci_green?(_pull_request), do: false

  defp required_checks_reported?(%{
         pull_request: %{head: head},
         required_checks: %{commit: head} = checks
       })
       when is_binary(head),
       do: checks.required -- checks.reported == []

  defp required_checks_reported?(_facts), do: false

  defp review_passed?(%{
         pull_request: %{head: head},
         code_review: %{commit: head, verdict: "pass"}
       })
       when is_binary(head),
       do: true

  defp review_passed?(_facts), do: false

  # Scenario: No merge without approval, green CI and a passed review on the head.
  property "for any Facts and any earlier walks, a merge comes only from a Card in Review that passes the gate" do
    check all({card, facts, saved} <- CoreGenerators.history(), max_runs: 1_000) do
      {walk, _results} = Lifecycle.walk(card, facts, saved)

      if walk.fix == :merge_pull_request do
        assert walk.stage == :review
        assert for({name, false} <- gate(facts), do: name) == []
      end
    end
  end

  # Scenario: A missing Fact fails closed.
  property "an open pull request with no ci_commit, or no required_checks Fact, waits at its Check and gets no merge" do
    check all(
            {card, facts, saved} <- CoreGenerators.history(),
            pull_request <- CoreGenerators.pull_request(),
            is_integer(pull_request.number) and not pull_request.merged,
            missing <- member_of([:ci_commit, :required_checks])
          ) do
      {facts, check} =
        case missing do
          :ci_commit ->
            {Facts.put(facts, %{pull_request | ci_commit: nil}), CommitMatches}

          :required_checks ->
            {facts |> Facts.put(pull_request) |> Map.delete(:required_checks),
             RequiredChecksReported}
        end

      assert check.check(facts) == :wait

      {walk, _results} = Lifecycle.walk(card, facts, saved)
      refute walk.fix == :merge_pull_request
    end
  end

  # The generator reaches each Stage and the merge, so the first property tests the merge, not only its absence.
  test "the walks of the generated histories reach each Stage and the merge" do
    walks =
      for {card, facts, saved} <- Enum.take(CoreGenerators.history(), 2_000),
          do: card |> Lifecycle.walk(facts, saved) |> elem(0)

    assert walks |> Enum.map(& &1.stage) |> MapSet.new() ==
             MapSet.new([:draft, :build, :review, :done])

    assert Enum.any?(walks, &(&1.fix == :merge_pull_request))
  end
end
