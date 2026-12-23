# The Count of a Page Load Holds One Render of the Ended Page

**Date:** Wed 2026-12-23

**Status:** accepted. The TechLead chose to keep the extra work out of the count in
[card 730: The work budget test of the Progress page counts the same work in each run, instead of failing CI at random with a count over its budget](https://git.dendral.net/dendral/conductor/issues/730).
The Engineer of card 730 chose to keep one render in the count.

## Context

CI once counted 2,264,063 reductions for `/progress`, over its budget of 2,000,000. The same code then passed four
times. The page did not do more work: the test did. `ConductorWeb.DisplayLoads.loaded/1` rendered the whole page twice
in each round of its wait. A round started each time it found a graph drawing that still ran. One render costs up to
540,000 reductions of the test process. So slower drawings gave more rounds, and a higher count.

## Decision

`loaded/1` waits with no render, then renders the ended page once. The budgets stay as they are.

## Alternatives

- **A higher budget.** Rejected: it hides a page that gets slower.
- **The lowest of three counts.** Rejected: the extra work does not come from the Erlang VM.
- **No render in the count.** Rejected: the count of the Progress page falls to about 640,000, so a page that does
  three times the work passes the budget of 2,000,000. Card 730 sets no new budget.

## Consequences

- 50 loads on a busy CPU give counts that differ by about 1% to 4%.
- Each test that waits with `loaded/1` renders the page fewer times.
- The count still holds a part that is the test's own: the one render. It grows with the size of the page.
