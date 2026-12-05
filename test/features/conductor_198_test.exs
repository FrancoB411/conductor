defmodule Conductor.Features.Conductor198Test do
  # Pending stubs of card 198: Conductor holds the merge of a Card while a shortcut tag that the Card fixes stays in
  # the code (the NoShortcuts Check). Each stub names the Card, the guide section and how to build it; the Card turns
  # each stub into a Cabbage test first, then builds until it passes (conductor#138).
  use Conductor.PendingFeature, file: "conductor-198.feature"

  # Card: http://127.0.0.1:3000/dendral/conductor/issues/198
  # Design: guides/architecture/validation-and-review.md#6-shortcut-tags (line 89), "Shortcut fix check"; the
  # NoShortcuts row of guides/architecture/card-lifecycle.md#reviewtodone (line 185).
  # Build: lib/conductor/core/lifecycle/check_steps/no_shortcuts.ex in transitions/review_to_done.ex after
  # MasterCurrent, and lib/conductor/commands/find_shortcuts.ex, which searches the newest commit and posts a marker
  # that the MarkerReader reads back as a Fact (the pattern of ReviewCode).
  # Prove: given a Card in Review whose body lists a tag that the newest commit holds, when the Walk runs
  # ReviewToDone, then NoShortcuts gives Fail, the Card shows the tag and its file, and no merge runs. Run the Walk
  # twice on one commit: the search Command runs once (fingerprint: the commit and the list).
  # Capacity: none (the marker is one comment for each commit). Laws: none.
  @tag card: 198
  pending "A listed tag stays in the code"

  # Card: http://127.0.0.1:3000/dendral/conductor/issues/198
  # Design: guides/architecture/validation-and-review.md#6-shortcut-tags (line 89), "Shortcut fix check".
  # Build: the same Check; a body with no "Fixes shortcuts:" line gives Pass with no Command.
  # Prove: given the same Card after the Engineer removed the tag, when the Walk runs ReviewToDone, then NoShortcuts
  # gives Pass and the Walk goes on to CodeReviewPassed.
  # Capacity: none. Laws: none.
  @tag card: 198
  pending "The listed tags are gone"
end
