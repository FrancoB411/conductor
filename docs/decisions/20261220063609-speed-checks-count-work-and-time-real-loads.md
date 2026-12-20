# Speed Checks Count Work in CI and Time Real Page Loads After the Deploy

**Date:** Sat 2026-12-19

**Status:** accepted. The Owner asked for speed measures on every relevant Card, with no edit per Card, on
2026-12-19. The TechLead wrote the design in
[card 611: CI counts the work of every Query and page load, and the Progress tray shows the page load p90, instead of no speed check after a Card merges](https://git.dendral.net/dendral/conductor/issues/611).

## Context

On 2026-12-19 the Progress page took 21 s to load, and no check and no measure saw it. Two earlier speed checks timed a
busy machine, and both went away. [Dendral-Platform#39](https://git.dendral.net/dendral/Dendral-Platform/issues/39)
ran Lighthouse on a preview of each pull request, and it was too slow to keep.
[harness#246](https://git.dendral.net/dendral/harness/issues/246) removed a wall-clock limit, because it failed on a
busy CI runner, not on slow code.

## Decision

The TechLead chose items 1, 2 and 4 in card 611, on the Owner's word of 2026-12-19. The Engineer of card 611 chose
item 3 on 2026-12-20, from the counts that the Engineer measured at master. Item 3 replaces the Card's "twice the
highest count at master". The last alternative below gives the reason.

1. **CI counts the work, never the time.** `test/architecture/work_budget_test.exs` sums the reductions of each Query
   and of each page load, with the data of 1,000 Card runs. A reduction count gives the same answer on a busy runner.
2. **The test reads its targets from the code.** It lists each function of each Query module of the app, and each
   live route of the router. So a new Query or page falls under it with no edit, and no Card needs to ask for it.
3. **One default budget for each kind, and an own budget for a big target.** The default budget is about 1.5 times
   the highest count at master of the targets with no budget of their own. A big Query or page declares its own
   budget in the metadata of its docs, about 1.5 times its count, with its reason in a comment. So the test file
   names no target.
4. **Conductor times real page loads after the deploy.** The background load of each page sends a telemetry span.
   A handler keeps today's durations in memory, and the tray shows "Page load (p90)" by the hour, against 2 s.

## Alternatives

- **A wall-clock limit in CI.** Rejected: harness#246 removed one.
- **Lighthouse on each pull request.** Rejected: Dendral-Platform#39 was too slow to keep.
- **LiveDashboard only.** Rejected: it keeps no history and shows no goal.
- **A table of page loads.** Not now: the tray needs today only.
- **A list of the targets by hand.** Rejected: a forgotten edit leaves a new Query or page unchecked.
- **One default budget of twice the highest count, as the Card first said.** Rejected: the highest counts are
  about 3 million reductions and most counts are under 10,000. So a small Query could grow hundreds of times and pass. A
  target that reads every Stop twice also sits at twice its count, on the edge of such a budget.

## Consequences

- A change that doubles the work of the biggest target of each kind fails CI, and the failure names the target and
  its count. A small target can grow more before it fails: a Query of 3,000 reductions passes up to the default of
  14,000. A target that needs a tighter budget declares its own.
- A restart loses the page loads of today before it.
- A reduction count misses time that a process waits, for example on Gitea. The page loads make no Gitea call
  ([conductor#603](https://git.dendral.net/dendral/conductor/issues/603)).
