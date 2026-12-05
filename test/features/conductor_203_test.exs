defmodule Conductor.Features.Conductor203Test do
  # Pending stubs of card 203: the Owner sets how many Engineers run at one time on the Controls page, and a Card in
  # Build waits its turn in Board order. The Card turns each stub into a Cabbage test first, then builds until it
  # passes (conductor#138). The rate scenario depends on the change failure rate of card 94.
  use Conductor.PendingFeature, file: "conductor-203.feature"

  # Card: http://127.0.0.1:3000/dendral/conductor/issues/203
  # Design: guides/architecture/card-lifecycle.md#drafttobuild (line 166), "Which Card gets an Engineer", and
  # guides/architecture/ui-and-operations.md#3-controls-and-token-tracking (line 37), "The Owner changes Settings".
  # Build: lib/conductor/core/command_picker.ex picks StartEngineer only while the running count is under the limit;
  # a settings table of the StateKeeper (lib/conductor/runtime/state_keeper.ex, runtime/storage/) with its bound; the
  # Controls page lib/conductor_web/live/controls_live.ex and its route, for the Owner's Role.
  # Prove: given the limit 2 and two running test Engineers, when the Owner moves a third Card into Build (the test
  # GitHost), then the pass picks no StartEngineer for it and the Card stays in Build. A property test: for any Cards
  # in Build and any limit, the CommandPicker never starts more Engineers than the limit.
  # Capacity: the settings table states its bound and remover (guides/architecture/capacity.md, rule 1).
  # Laws: the CommandPicker laws of test/laws (card 64) cover the limit.
  @tag card: 203
  pending "A Card waits at the limit"

  # Card: http://127.0.0.1:3000/dendral/conductor/issues/203
  # Design: guides/architecture/card-lifecycle.md#drafttobuild (line 166), "Which Card gets an Engineer": the top Card
  # of the Build column that has none.
  # Build: the same pick, by the Build rank that the Board Sensor reports (lib/conductor/inputs/sensors/board.ex).
  # Prove: given two Cards that wait in Build, when one running Engineer ends (the test Engineer), then the next pass
  # starts the Engineer of the higher Card of the Build column, and not of the lower one.
  # Capacity: none. Laws: the CommandPicker laws of test/laws (card 64).
  @tag card: 203
  pending "The top waiting Card starts when an Engineer ends"

  # Card: http://127.0.0.1:3000/dendral/conductor/issues/203
  # Design: guides/architecture/card-lifecycle.md#drafttobuild (line 166) is the nearest section; the rule is new
  # design that the Owner approved on 2026-12-04 (the Card, "The limit follows the change failure rate"), and the Card
  # writes it there when it ships.
  # Build: a pure rule in lib/conductor/core/ that reads the change failure rate of the last 7 days (the Performance
  # measures of card 94), the low and high thresholds and the maximum from the Settings, and gives the new limit; the
  # StateKeeper saves the limit and publishes one Event for a change.
  # Prove: given the limit 3, the high threshold 25% and a rate of 40%, when the Poller runs two passes, then the
  # limit is 2 and one Event names the change. The limit never goes below 1 and never above the maximum.
  # Capacity: the limit is one Setting row. Laws: none.
  @tag card: 203
  pending "A high change failure rate lowers the limit by one, once"

  # Card: http://127.0.0.1:3000/dendral/conductor/issues/203
  # Design: guides/architecture/ui-and-operations.md#3-controls-and-token-tracking (line 37), the Controls page; its
  # look is the approved screen test/visual/designs/controls.html with its states (card 248,
  # test/visual/designs/README.md).
  # Build: the page from the function components of lib/conductor_web/components/ that card 248 made, on the one theme
  # of assets/css/app.css; no literal color or length (test/architecture/theme_values_test.exs).
  # Prove: a visual test that snapshots both at 1440 px and 390 px: the real Controls page in each state (empty,
  # saved, invalid, error), next to the approved screen, and the storybook pages of its components in each story
  # state (Playwright, test/visual/).
  # Capacity: none. Laws: none.
  @tag card: 203
  pending "The Controls page matches its approved design"
end
