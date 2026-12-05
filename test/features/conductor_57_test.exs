defmodule Conductor.Features.Conductor57Test do
  # Pending stubs of card 57: the Engineer always works from the latest Card state, without a reminder or a prompt.
  # The design review comes first, and the Owner picks the design. The Card turns each stub into a Cabbage test first,
  # then builds until it passes (conductor#138).
  use Conductor.PendingFeature, file: "conductor-57.feature"

  # Card: http://127.0.0.1:3000/dendral/conductor/issues/57
  # Design: guides/architecture/modules.md#5-conductorcore-libconductorcore (line 66), "Engineer feedback", is the one
  # existing idea to weigh; the Owner picks the design from the Stop data of card 53.
  # Build: the TechLead lists the options for each input and the Owner picks one; the TechLead writes
  # docs/decisions/<timestamp>-inputs-reach-the-engineer.md and fills the plan of the Card.
  # Prove: given the Stops of card 53 with the Cause "an input did not reach the Engineer", when the design review is
  # complete, then one decision record in docs/decisions/ names the design and the four inputs; the test reads the
  # record.
  # Capacity: none. Laws: none.
  @tag card: 57
  pending "The design review picks a design from the Stop data"

  # Card: http://127.0.0.1:3000/dendral/conductor/issues/57
  # Design: guides/architecture/modules.md#5-conductorcore-libconductorcore (line 66), "Engineer feedback", item 1:
  # Conductor types one line into the Engineer's session on a change; guides/architecture/loop-and-state.md#3-sensors
  # (line 66): the GitHost Sensor reads comments.
  # Build: a Fact for the new comments of the Owner and the TechLead on the Card and its pull request in
  # lib/conductor/inputs/sensors/git_host.ex, and a pick of TellEngineer in lib/conductor/core/command_picker.ex,
  # fingerprinted by the comment.
  # Prove: given a Card in Build, when the TechLead posts a comment on the Card or its pull request (the test GitHost),
  # then the test Engineer gets one line with the comment, and no person passes it on.
  # Capacity: the card_states row keeps the Facts of an open Card. Laws: the CommandPicker laws of test/laws (card 64).
  @tag card: 57
  pending "A new comment of the TechLead reaches the Engineer"

  # Card: http://127.0.0.1:3000/dendral/conductor/issues/57
  # Design: guides/architecture/card-lifecycle.md#the-owners-two-approvals (line 148): when the Story changes after
  # the move, the Conductor writes one comment and the Card goes on; the Engineer must read the new text.
  # Build: a Fact for the Card text (the GitHost Sensor reads it already for ReportChange) and the same TellEngineer
  # pick on a change in Build, fingerprinted by the text.
  # Prove: given a Card in Build, when the Owner changes the text of the Card, then the test Engineer gets one line
  # that tells it to read the Card again.
  # Capacity: none. Laws: the CommandPicker laws of test/laws (card 64).
  @tag card: 57
  pending "A change to the Card text in Build reaches the Engineer"

  # Card: http://127.0.0.1:3000/dendral/conductor/issues/57
  # Design: guides/architecture/modules.md#5-conductorcore-libconductorcore (line 67), "Immediate updates": Conductor
  # sends only changed results; guides/architecture/card-lifecycle.md#4-fixes (line 226): a fix runs once for each
  # new input.
  # Build: the fingerprint of the line is the changed result, so ObanUniqueJob drops the repeat.
  # Prove: given a Card in Build, when a Check result or the CI result changes and then shows again, then the test
  # Engineer gets the change once and nothing for the repeat.
  # Capacity: none. Laws: the CommandPicker laws of test/laws (card 64).
  @tag card: 57
  pending "A changed Check result or CI result reaches the Engineer once"
end
