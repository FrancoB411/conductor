# Engineers Start From the Build Queue, Under the Engineer Limit

**Status:** accepted. The Owner chose the Engineer limit and the rate rule in
[card 203: The Owner sets how many Engineers run at one time on the Controls page, and a Card in Build waits its turn in Board order](https://git.dendral.net/dendral/conductor/issues/203)
(2026-12-04). The TechLead chose the read-only Controls page on 2026-12-07. The Engineer of card 203 decided the
details below while it built the Card (2026-12-07). It replaces the rule of [0033](0033-engineer-from-the-build-stage.md)
that each Event of a Card in Build picks the start of its Engineer.

## Context

Every Card in Build got an Engineer: the CommandPicker picked StartEngineer from each `CardChanged` Event of a Card in
Build. When the Owner moved many Cards at once, all Engineers started together on one machine and one model quota. A
limit needs a view of all the Cards in Build and all the running Engineers, and one Event of one Card has neither.

## Decision

1. **`pick/2` starts no Engineer.** The StateKeeper publishes a `BuildQueue` Event: the Cards in Build that wait, in
   the Owner's Board order, the count of running Engineers, and the limit. `CommandPicker.admit/1` picks the start of
   each top waiting Card while fewer Engineers than the limit run.
2. **The turns come at three times:** each `BuildOrder` Fact of the board reconcile, each `Engineers` Fact, and each
   Fact that steps a Card's walk into Build, such as the read of a webhook. So a drag into Build still starts the
   Engineer within one board pass.
3. **A Card waits until its Engineer starts once.** A Card with a kept start job in ObanUniqueJob does not wait, so an
   Engineer that exits while its Card's work goes on frees its place, and its Card does not take a second one.
4. **A start that ran since the newest `Engineers` Fact counts as running**, so the board reconcile between two
   `Engineers` Facts starts no Engineer past the limit. After a restart each kept start counts as running until the
   first `Engineers` Fact.
5. **The Settings live in the `settings` table**, which the StateKeeper reads at each pass. The Owner saves them with
   the Command `set_setting`, which only the Owner may send. The Controls page shows them read only, because the web
   app cannot prove the Owner and the API refuses a browser.
6. **The limit follows the change failure rate of the newest saved week**, once for each week: the StateKeeper saves
   the week in which the limit last moved.

## Alternatives

- **Keep the start in `pick/2`, with a flag on `CardChanged` that the StateKeeper sets.** Rejected: the flag carries the
  view of all Cards into the Event of one Card, and the laws of `pick/2` then prove nothing about the limit.
- **Turns at the `Engineers` Fact only.** Rejected: a drag into Build would wait up to two Poller passes, against the
  10 seconds of conductor#20.
- **A form on the Controls page with no proof of the Owner.** Rejected: each Engineer is a local user, so a form on
  the loopback address would let an Engineer change the limit.

## Consequences

- The laws of `pick/2` lose the start of the Engineer: an Event gives at most the fix, the Fresh Start and the move.
- The start of an Engineer is one more place for a test to drive: a test that reads one Card sends its Build order.
- The change failure rate moves the limit once a week at most, so the Owner sees one Event for each move.
