defmodule Conductor.Features.Conductor70Test do
  # Pending stubs of card 70: a risk Check scores each Card, its Score picks the check list, and the Owner sees the
  # Ready Cards ranked by hours saved per hour of build. The Card has five open questions and depends on the check
  # lists per type label. The Card turns each stub into a Cabbage test first, then builds until it passes
  # (conductor#138).
  use Conductor.PendingFeature, file: "conductor-70.feature"

  # Card: https://git.dendral.net/dendral/conductor/issues/70
  # Design: guides/architecture/validation-and-review.md#5-code-review (line 83), "Two kinds of row": a review Check
  # writes Pass/Fail rows, Score rows or both; guides/architecture/modules.md#5-conductorcore-libconductorcore
  # (line 63), "Reviews".
  # Build: a review Check module in lib/conductor/core/lifecycle/checks/ that waits on outside work, a Command that
  # runs one bounded call through lib/conductor/adapters/reviewer.ex with a prompt in priv/prompts/reviewer/, and the
  # risk rows as a marker comment that the MarkerReader reads back.
  # Prove: given a Card in review (a recorded model answer), when the risk Check runs, then its comment lists at most
  # 5 risks, each with likelihood, impact, undo, found by and response, and one Score row with its reason.
  # Capacity: none (one marker for each commit). Laws: none.
  @tag card: 70
  pending "The risk Check lists the risks"

  # Card: https://git.dendral.net/dendral/conductor/issues/70
  # Design: guides/architecture/validation-and-review.md#5-code-review (line 87), "Threshold": the module states when
  # a Score is a Fail; guides/architecture/card-lifecycle.md#the-owners-two-approvals (line 143) for the Owner's
  # approval of an irreversible step.
  # Build: the same Check: a risk with impact high and undo no, and no Owner approval in the Card text, gives Fail
  # with the change the Card needs.
  # Prove: given a Card with an irreversible step and no Owner approval in its text (a recorded answer), when the risk
  # Check runs, then that risk shows impact high and undo no, and the Check records Fail with the needed change.
  # Capacity: none. Laws: none.
  @tag card: 70
  pending "An unhandled high risk fails"

  # Card: https://git.dendral.net/dendral/conductor/issues/70
  # Design: guides/architecture/ui-and-operations.md#5-ci-checks-and-code-boundaries (line 75): the checks that run
  # before a merge; the check list per type label is the roadmap step "After" that this Card depends on.
  # Build: the Score picks the check list of the Card (the profiles of the roadmap step), so a text-only Card runs
  # the secret scan and not the test suite.
  # Prove: given a Card whose diff changes only Markdown files, when the risk Check runs, then it says "No risk above
  # low." and the Card's check list has the secret scan and not the test suite.
  # Capacity: none. Laws: none.
  @tag card: 70
  pending "A text-only Card gets the short check list"

  # Card: https://git.dendral.net/dendral/conductor/issues/70
  # Design: guides/architecture/ui-and-operations.md#2-displays-and-the-progress-page (line 20) is the nearest
  # section: the ranking is a Display or an API Query (the Card's open question 5).
  # Build: an estimate on each Card and hours saved per week for each metric, read from the Card text; a pure payback
  # function in lib/conductor/core/ (payback weeks = estimate / hours saved per week, lowest first) and the page or
  # Query that shows the ranked Ready Cards.
  # Prove: given Card A (3 hours a week, estimate 6 hours) and Card B (1 hour a week, estimate 8 hours) as recorded
  # Cards, when the Owner opens the ranking, then Card A is above Card B with "payback 2 weeks" and "payback 8 weeks".
  # Capacity: none. Laws: none.
  @tag card: 70
  pending "Ready Cards are ranked by payback"

  # Card: https://git.dendral.net/dendral/conductor/issues/70
  # Design: guides/architecture/ui-and-operations.md#2-displays-and-the-progress-page (line 20), as above.
  # Build: the same pure function puts a Card with no saving in hours last and names the gap.
  # Prove: given a Ready Card that names no saving in hours, when the Owner opens the ranking, then the Card is at the
  # bottom with "no saving in hours"; an empty Ready list gives an empty ranking.
  # Capacity: none. Laws: none.
  @tag card: 70
  pending "A Card with no value in hours is named, not hidden"

  # Card: https://git.dendral.net/dendral/conductor/issues/70
  # Design: guides/architecture/ui-and-operations.md#2-displays-and-the-progress-page (line 20), as above.
  # Build: after a merge, the real hours of the Card (the lead time of card 94, or the Engineer sessions' time) show
  # next to the estimate.
  # Prove: given a merged Card with an estimate of 6 hours and 9 hours of work, when the Owner opens the ranking, then
  # the Card shows "estimate 6 h, actual 9 h".
  # Capacity: none. Laws: none.
  @tag card: 70
  pending "The estimate is checked after the merge"
end
