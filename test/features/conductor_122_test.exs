defmodule Conductor.Features.Conductor122Test do
  # Pending stubs of card 122: each Transition runs every Check of card-lifecycle.md, so a Card moves only when the
  # design says it may. A Draft: the TechLead designs it before Build and may split it by Transition. The Card turns
  # each stub into a Cabbage test first, then builds until it passes (conductor#138). The feature file says Check, the
  # word of card 54. SpecValid is card 199, EpicTestMatchesFeature card 201, NoShortcuts card 198 and MasterCurrent
  # card 49.
  use Conductor.PendingFeature, file: "conductor-122.feature"

  # Card: http://127.0.0.1:3000/dendral/conductor/issues/122
  # Design: guides/architecture/card-lifecycle.md#drafttobuild (line 150), the NoBlockers row: the GitHost lists no
  # open Card that this Card waits on.
  # Build: lib/conductor/core/lifecycle/checks/no_blockers.ex (pure, on the dependencies Fact of the GitHost Sensor)
  # in transitions/draft_to_build.ex after MovedIntoBuild, and in transitions/build_to_review.ex first; remove the
  # shortcut tags that name this Card in lib/conductor/core/lifecycle/transitions/.
  # Prove: given a Card in Draft that names an open blocker (the test GitHost's dependencies), when the Owner moves it
  # into Build, then the Walk stops at NoBlockers, no Engineer starts, and the Card says why.
  # Capacity: none. Laws: none.
  @tag card: 122
  pending "A Card with an open blocker stays in Draft"

  # Card: http://127.0.0.1:3000/dendral/conductor/issues/122
  # Design: guides/architecture/card-lifecycle.md#3-transitions-and-checks (line 28) and its three tables
  # (#drafttobuild, #buildtoreview, #reviewtodone).
  # Build: each module of lib/conductor/core/lifecycle/transitions/ lists the Check modules of its table, in the
  # table's order; the missing Checks (NotDraft, CommitMatches, NoConflicts, RequiredChecksReported, NotHeld) get a
  # module each in lifecycle/checks/, or the TechLead splits them into Cards and the guide marks them.
  # Prove: given the tables of guides/architecture/card-lifecycle.md (read as test/support/shared_guides.ex reads a
  # table), when the test reads the Checks of each Transition module, then the names and the order match the table.
  # Capacity: none. Laws: none.
  @tag card: 122
  pending "Each Transition lists the Checks of its table"
end
