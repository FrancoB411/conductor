defmodule Conductor.Features.Conductor202Test do
  # Pending stubs of card 202: the Owner sees the Building label only on a Card whose Engineer runs, because Conductor
  # removes it whenever the Engineer stops. The Card turns each stub into a Cabbage test first, then builds until it
  # passes (conductor#138).
  use Conductor.PendingFeature, file: "conductor-202.feature"

  # Card: http://127.0.0.1:3000/dendral/conductor/issues/202
  # Design: guides/architecture/card-lifecycle.md#drafttobuild (line 166), "The Building label".
  # Build: lib/conductor/core/command_picker.ex picks one label removal when the Facts say the label is set and no
  # Engineer runs (a Fact for the Card's labels in lib/conductor/inputs/sensors/git_host.ex or board.ex if none
  # exists); the removal reuses GitHost.remove_label/2, as a small Command or a clause of stop_engineer.
  # Prove: given a Card in Build with the Building label (the test GitHost), when the test Engineer ends and the
  # Engineers Sensor runs, then the next Poller pass removes the label once, fingerprinted by the Engineer's end.
  # Capacity: none. Laws: the CommandPicker laws of test/laws (card 64) cover the new pick.
  @tag card: 202
  pending "An Engineer exits on a Card in Build"

  # Card: http://127.0.0.1:3000/dendral/conductor/issues/202
  # Design: guides/architecture/card-lifecycle.md#drafttobuild (line 166), "The Building label": Conductor adds the
  # label when it spawns the Card's Engineer.
  # Build: the existing StartEngineer path; the test proves the label comes back after a removal.
  # Prove: given the same Card with no label, when Conductor starts its Engineer again, then the Card has the
  # Building label and no second removal is picked.
  # Capacity: none. Laws: none.
  @tag card: 202
  pending "A restarted Engineer gets the label again"
end
