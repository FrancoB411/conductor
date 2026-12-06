defmodule Conductor.Features.Conductor182Test do
  # Pending stubs of card 182: the Owner sees each Card's state, its time and the Delays on the Progress page, which
  # replaces the Board labels; the page also shows the burn-down of the Known breaks and the Performance measures of
  # card 94. A Draft: the TechLead designs it before Build. The Card turns each stub into a Cabbage test first, then
  # builds until it passes (conductor#138).
  use Conductor.PendingFeature, file: "conductor-182.feature"

  # Card: http://127.0.0.1:3000/dendral/conductor/issues/182
  # Design: guides/architecture/ui-and-operations.md#2-displays-and-the-progress-page (line 25), "The Progress page
  # shows three views", view 1, the Engineer lanes.
  # Build: lib/conductor_web/live/progress_live.ex and its route; the page subscribes to the EventBus first, then loads
  # the snapshot from the StateKeeper (the to-do Query of card 83 and the Stops read); it computes the time in state
  # from the Clock time of the Event.
  # Prove: given two Cards in Build, one working and one waiting on CI for 5 minutes (recorded Facts and a Clock Fact),
  # when the Owner opens /progress (Phoenix.LiveViewTest), then each Card shows its state and its time in that state
  # by element id.
  # Capacity: none. Laws: none.
  @tag card: 182
  pending "The Owner sees each active Card and its time in state"

  # Card: http://127.0.0.1:3000/dendral/conductor/issues/182
  # Design: guides/architecture/ui-and-operations.md#2-displays-and-the-progress-page (line 29): the Owner's to-do list
  # holds the Delays, the TechLead's the Waits under budget; conductor#182 replaces the labels.
  # Build: the page reads the to-do Query of each Role (lib/conductor/inputs/api/queries/to_do.ex) and shows the
  # Owner's Delays and the TechLead's Waits in two lists; the Now and Delay labels of card 83 go.
  # Prove: given one Delay and one Wait under budget, when the Owner opens /progress, then the Owner's list shows the
  # Delay only, and the TechLead's list shows the Wait.
  # Capacity: none. Laws: none.
  @tag card: 182
  pending "The Owner's to-do list shows only Delays"

  # Card: http://127.0.0.1:3000/dendral/conductor/issues/182
  # Design: guides/architecture/ui-and-operations.md#2-displays-and-the-progress-page (line 28) is the nearest section
  # (the Epic graphs); the burn-down is new design that the Owner approves before Build (the Card, "The burn-down of a
  # group of Cards").
  # Build: a daily count on the Poller of the open and closed Cards of the Known breaks list of card 138 through the
  # GitHost Adapter, one row for each day (date, Total, Closed, Open) in the StateKeeper, shown next to the roadmap
  # graph; the hand table leaves ROADMAP.md; lib/conductor/core/roadmap.ex writes the open and ready counts in the
  # first lines of ROADMAP-GRAPH.md.
  # Prove: given a recorded GitHost answer with 35 listed Cards and 2 closed, when the day's count runs and the Owner
  # opens /progress, then one row shows the date, Total 35, Closed 2 and Open 33, and ROADMAP.md has no burn-down table.
  # Capacity: one row for each day; the store states its bound after 30 days and its remover. Laws: none.
  @tag card: 182
  pending "Conductor counts the burn-down of a group of Cards each day"

  # Card: http://127.0.0.1:3000/dendral/conductor/issues/182
  # Design: guides/architecture/ui-and-operations.md#2-displays-and-the-progress-page (line 25) is the nearest section;
  # the measures are new design that the Owner approved on 2026-12-04 (card 94, "Performance measures").
  # Build: the page reads the measures of card 94 (their Query) and shows each measure, its goal and its trend over the
  # last 4 weeks, next to the burn-down; this Card computes no measure.
  # Prove: given 4 weeks of saved measures, when the Owner opens /progress, then the page shows the six measures with
  # their goals and trends, and tokens per card shows "not measured" until card 117 is built.
  # Capacity: none. Laws: none.
  @tag card: 182
  pending "The Owner sees the six Performance measures and their trend"

  # Card: http://127.0.0.1:3000/dendral/conductor/issues/182
  # Design: guides/architecture/ui-and-operations.md#2-displays-and-the-progress-page (line 25), the Progress page; its
  # look is the approved screens test/visual/designs/progress.html and test/visual/designs/board.html, each with its
  # data states (card 248, test/visual/designs/README.md).
  # Build: the page and the board from the function components of lib/conductor_web/components/ that card 248 made,
  # on the one theme of assets/css/app.css; no literal color or length (test/architecture/theme_values_test.exs).
  # Prove: a visual test that snapshots both at 1440 px and 390 px: the real /progress and the public board in each
  # data state (empty, one, short, long, error), next to the approved screen, and the storybook pages of their
  # components in each story state (Playwright, test/visual/).
  # Capacity: none. Laws: none.
  @tag card: 182
  pending "The Progress page and the public board match their approved designs"
end
