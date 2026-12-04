# A Stop Past Its Time Budget Is a Delay, and a Delay Starts One Alert

## Context

conductor#83 makes each Card show what it is doing, and alerts the Owner of each Delay. ADR 0026 (item 2) says that a
Stop changes nothing: the StateKeeper records it, and it starts no Command. conductor#53 built the record: each Stop has
one Cause, a start and an end, and a Card has one open Stop at most. But every `no-reason` Stop counted as a Delay at
once, and most of them ended in 4 to 60 seconds. The harness tried a to-do list of every step before, and it filled
with noise. The Mailer has no adapter, and the Activepieces URL is not set.

The Owner approved Board labels as a shortcut on Fri 2026-12-04: "So this card is a shortcut and the design card ends
the shortcut." conductor#182 (the Progress page) is the upgrade.

## Decision

This record amends item 2 of [ADR 0026](0026-record-stops-before-checks.md): **a Stop starts no Command; a Delay starts
one alert**, and a Stop that lasts 2 minutes shows on its Card. The rest of ADR 0026 stays.

1. **A Delay is a Stop past the time budget of its Cause.** `Conductor.Core.Stops` holds one fixed budget for each
   Cause: `no-reason` 10 minutes, `owner-decision` 30, `ci-running` 30, `ci-failed` 15, `conductor-error` 30, and
   `merge-not-run` 0 (its 10 minutes are in its start already). `session-not-ended` has no budget: only the TechLead's
   to-do list shows it. conductor#94 sets the budgets from history.
2. **The StateKeeper saves the Delay once.** At a Clock Fact the StopRecorder writes `stops.delayed_at` and returns a
   `StopChanged` Event. The StateKeeper publishes it. The Stop modules still name no EventBus, no Command and no
   Adapter.
3. **The Board shows the state.** A Stop that has lasted 2 minutes puts one `Now: <state>` label on its Card, such as
   `Now: waiting on CI`. Its end puts `Now: working`. Gitea's timeline of the Card shows when each label came, so the
   Owner sees for how long. A shorter Stop shows nothing.
4. **A Delay alerts the Owner on the Board.** The `Delay` label and one comment with the Cause and the start. The end
   of the Stop removes the label. A filter on `Delay` is the Owner's to-do list.
5. **One Command for each change of each Stop.** The fingerprints are `<card>:now:<stop id>`,
   `<card>:now-end:<stop id>` and `<card>:delay:<stop id>`. The StopRecorder keeps the shown Stops in memory only.
   After a restart, the first Clock Fact gives the Events of the long open Stops again, and ObanUniqueJob drops the
   repeats.
6. **One to-do list, filtered by Role.** `Conductor.Core.ToDo` gives the Owner the Delays and the TechLead the Waits
   under budget, the least time left first. The API Query `to_do` serves the list of the caller's Role, at the time of
   the last Clock Fact.

## Alternatives

- **Email now.** Rejected: the Mailer has no adapter, the URL is not set, and the Owner does not look there.
- **A Delay at once for `no-reason`.** Rejected: most such Stops end within a minute, so the list fills with noise.
- **A label for each Stop from its start.** Rejected: the Card's labels would change every few seconds.

## Consequences

- The Owner sees one alert for each Delay, at most one for each Card, and never more Delays than Cards.
- A Card in Build with no Engineer now shows `Now: stopped` and becomes a Delay after 10 minutes.
- The `Now:` labels and the `Delay` label are org labels. The Owner makes them once in the Gitea interface: `Delay`,
  `Now: working`, `Now: stopped`, `Now: waiting on the Owner`, `Now: waiting on CI`, `Now: CI failed`,
  `Now: Conductor error`, `Now: waiting on the merge` and `Now: session not ended`.
- The new copy reads `stops.delayed_at`, which its migration adds after the hand-over. Until then a read of the open
  Stops fails, the StateKeeper logs it, and the next Clock Fact tries again.
