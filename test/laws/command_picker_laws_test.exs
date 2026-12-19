defmodule Conductor.Laws.CommandPickerTest do
  @moduledoc """
  The laws job of CI (conductor#64): Lean checks the proof of each law of the CommandPicker, for every Event. The
  default `mix test` leaves these tests out; `MIX_ENV=laws mix test --only laws` runs them, in `nix develop`, where Elan
  is.
  """

  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Conductor.Core.CommandPicker
  alias Conductor.Core.Events
  alias Conductor.Core.Lifecycle.Transitions.BuildToReview
  alias Conductor.Core.Lifecycle.Transitions.DraftToBuild
  alias Conductor.Core.Lifecycle.Transitions.ReviewToDone
  alias Conductor.Laws

  @moduletag :laws
  # Lean takes about 15 seconds for the laws, and longer with no cache.
  @moduletag timeout: 600_000

  test "Lean checks the proof of each law of the CommandPicker" do
    assert Laws.verify() == :ok
  end

  # Unit: a copy of the CommandPicker whose move always carries the Draft column, not the column of its Stage.
  test "a copy of the CommandPicker that breaks one law fails that law only" do
    assert {:error, failed} =
             Laws.verify_broken("column: column_of(stage)", "column: column_of(:draft)")

    assert Map.keys(failed) == [:move_carries_its_column]
  end

  # conductor#473: the law RunAgainRunsTheFix holds for each Check with a fix, at the Stage of its Transition, and for
  # the code review in Build, where a failed review is the result of CodeReviewPassed.
  test "the table of the law RunAgainRunsTheFix holds the fix of each Check at the Stage of its Transition" do
    checks =
      for transition <- [DraftToBuild, BuildToReview, ReviewToDone],
          check <- transition.checks(),
          check.fix() != nil,
          uniq: true,
          do: {transition.from(), check.fix()}

    assert Enum.sort(Laws.stops()) == Enum.sort([{:build, :review_code} | checks])
  end

  # Unit: a copy of the CommandPicker that picks the code review in Review only, as before conductor#473: its clause for
  # Build becomes a second clause for Review.
  test "a copy of the CommandPicker with no code review in Build fails the law RunAgainRunsTheFix only" do
    assert {:error, failed} =
             Laws.verify_broken(
               "stage: :build, fix: :review_code, fingerprint: head})",
               "stage: :review, fix: :review_code, fingerprint: head})"
             )

    assert Map.keys(failed) == [:run_again_runs_the_fix]
  end

  # Unit: a copy of the CommandPicker that puts Review before Build in its column order (conductor#525).
  test "a copy of the CommandPicker with a wrong column order fails the law LaterFollowsTheStageOrder only" do
    assert {:error, failed} =
             Laws.verify_broken(~s({:review, "Review", 2}), ~s({:review, "Review", 0}))

    assert Map.keys(failed) == [:later_follows_the_stage_order]
  end

  # Unit: a copy of the CommandPicker whose merge queue also updates the head of a repo whose turn a Card holds
  # (conductor#548). The lemmas of the law sit in the namespace AtMostOneCommandOfEachKind, so a failed lemma names the
  # two laws of that namespace, and no other law.
  test "a copy of the CommandPicker that updates a held repo fails the law of the merge queue" do
    assert {:error, failed} =
             Laws.verify_broken("held: false} | repos]),", "held: _held} | repos]),")

    assert :at_most_one_command_of_each_kind_per_repo in Map.keys(failed)

    assert Map.keys(failed) --
             [
               :at_most_one_command_of_each_kind,
               :at_most_one_command_of_each_kind_per_repo
             ] == []
  end

  # conductor#525: "Events and the CommandPicker use one column order". Events marks a saved Card as behind exactly when
  # `later?/2` puts its Stage after its column, for any Stage and any column, a Board column or not.
  property "Events.behind?/2 gives what CommandPicker.later?/2 gives, for every Stage and column" do
    check all(
            stage <- member_of([:draft, :build, :review, :done]),
            column <-
              one_of([member_of(["Draft", "Build", "Review", "Done", nil]), string(:printable)])
          ) do
      assert Events.behind?(%{column: column}, %{stage: stage}) ==
               CommandPicker.later?(stage, column)
    end
  end
end
