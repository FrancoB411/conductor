defmodule Conductor.Features.Conductor210Test do
  # Pending stubs of card 210: once a week the TechLead gets the list of code that the code review scored lowest, so
  # the Owner can pick what to refactor. The Card turns each stub into a Cabbage test first, then builds until it
  # passes (conductor#138).
  use Conductor.PendingFeature, file: "conductor-210.feature"

  # Card: http://127.0.0.1:3000/dendral/conductor/issues/210
  # Design: guides/architecture/validation-and-review.md#5-code-review (line 89): "Once a week, Conductor reads every
  # Score row to find code to refactor"; the job runs on the Poller with the Clock's time
  # (guides/architecture/loop-and-state.md#6-timers).
  # Build: the Score rows of the review marker as Facts (lib/conductor/inputs/sensors/git_host/marker_reader.ex, if not
  # read yet), lib/conductor/core/refactor_list.ex (pure: rank the rows, lowest Score first, with its reason) and the
  # API Query lib/conductor/inputs/api/queries/refactor_list.ex for the TechLead's Role.
  # Prove: given three reviews of the week with Scores 5, 7 and 9 (recorded markers), when the weekly pass runs, then
  # the Query gives the code of Score 5 first with its reason; run the pass twice for one week and it saves one list.
  # Capacity: the stored lists state a bound and a remover (guides/architecture/capacity.md, rules 1 and 2). Laws: none.
  @tag card: 210
  pending "The weekly list names the lowest Scores"

  # Card: http://127.0.0.1:3000/dendral/conductor/issues/210
  # Design: guides/architecture/validation-and-review.md#5-code-review (line 89).
  # Build: the same pure function on an empty week, and the CommandPicker picks nothing for it.
  # Prove: given no code review this week, when the weekly pass runs, then the Query gives an empty list and the test
  # Oban queue holds no Command for it.
  # Capacity: none. Laws: none.
  @tag card: 210
  pending "An empty week gives an empty list"
end
