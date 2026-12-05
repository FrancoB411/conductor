defmodule Conductor.Features.Conductor94Test do
  # Pending stubs of card 94: the TechLead reads the Punch list of Stops through the API, Conductor sets the merge
  # time budget from its own merge history, and Conductor computes six Performance measures each day and each week.
  # A Draft: the TechLead designs it before Build; the Card's Story holds the measures only. The Card turns each stub
  # into a Cabbage test first, then builds until it passes (conductor#138).
  use Conductor.PendingFeature, file: "conductor-94.feature"

  # Card: http://127.0.0.1:3000/dendral/conductor/issues/94
  # Design: guides/ubiquitous-language.md#stops (line 116) defines the Stop, the Cause and the Time budget that the
  # measures and the Punch list read; the six measures are new design that the Owner approved on 2026-12-04 (the Card,
  # "Performance measures"), and the Card writes them into the guides when it ships.
  # Build: one pure function for each measure in lib/conductor/core/ (lead time, deploy frequency, change failure rate,
  # time to restore, Owner touches per card, tokens per card), one StateKeeper read of the Stops, the Gitea times and
  # the deploy results, and the API Query that gives the measures of a day or a week with their goals, scope first.
  # Prove: given a week with 3 merged Cards, one revert and one Stop that the Owner ended after 40 minutes (recorded
  # Facts), when the week's measures run, then each saved measure has the value of a hand count of the same data and
  # names Speed or Reliability, and no person typed a value.
  # Capacity: the saved measures state a bound (one row for each day and week) and a remover. Laws: none.
  @tag card: 94
  pending "Conductor computes the six measures for a week"

  # Card: http://127.0.0.1:3000/dendral/conductor/issues/94
  # Design: guides/architecture/ui-and-operations.md#3-controls-and-token-tracking (line 33): the token counts come
  # from the TokenCounter, which card 117 builds.
  # Build: the tokens-per-card measure gives "not measured" while no token count is recorded.
  # Prove: given no token counts recorded for any Card, when the day's measures run, then tokens per card shows "not
  # measured", not zero.
  # Capacity: none. Laws: none.
  @tag card: 94
  pending "Tokens per card is not measured before card 117 is built"
end
