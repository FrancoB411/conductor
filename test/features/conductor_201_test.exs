defmodule Conductor.Features.Conductor201Test do
  # Pending stubs of card 201: the Owner states a goal as an Epic Feature, and Conductor closes the Epic when the
  # Epic test of its Scenarios passes. The Card turns each stub into a Cabbage test first, then builds until it
  # passes (conductor#138). The TechLead may split it in two Cards (the Card's Open Questions).
  use Conductor.PendingFeature, file: "conductor-201.feature"

  # Card: http://127.0.0.1:3000/dendral/conductor/issues/201
  # Design: guides/architecture/card-lifecycle.md#epic-done (line 201).
  # Build: lib/conductor/core/epic.ex (pure: parse the Feature under "### Epic" and compare it with the Epic test),
  # lib/conductor/commands/close_epic.ex, its name in core/command_names.ex and its pick in core/command_picker.ex on
  # the merge of a Card of the Epic; the Engineer's first prompt (priv/prompts/engineer/first.md) gets the Feature.
  # Prove: given an Epic whose Epic test fails only on one Scenario and a Card that makes it pass, when the pull
  # request merges (the test GitHost), then the CommandPicker picks close_epic once and the Epic gets one comment
  # that names the merge. An Epic test with a :gap tag closes no Epic.
  # Capacity: none. Laws: the CommandPicker laws of test/laws (card 64) cover the new pick.
  @tag card: 201
  pending "The last Card of an Epic merges"

  # Card: http://127.0.0.1:3000/dendral/conductor/issues/201
  # Design: the EpicTestMatchesFeature row of guides/architecture/card-lifecycle.md#buildtoreview (line 168).
  # Build: lib/conductor/core/lifecycle/checks/epic_test_matches_feature.ex in transitions/build_to_review.ex after
  # ReviewNotFailed; its fix tells the Engineer (TellEngineer) to update the Epic test.
  # Prove: given an Epic whose Feature changed after its Epic test was written, when a Card of the Epic reaches
  # BuildToReview, then the Check gives Fail and the Engineer gets one line that names the Epic test.
  # Capacity: none. Laws: none.
  @tag card: 201
  pending "A Card with a stale Epic test waits in Build"
end
