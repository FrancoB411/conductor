# A New Decision Record Has a Date Line

**Date:** Wed 2026-12-23

**Status:** accepted. This record replaces one part of
[Timestamp names](20261204143036-timestamp-decision-names.md): the consequence that a new record has no "Date:" line.

## Context

The [README](README.md) of this log said that a new record has no "Date:" line. The shared guide, dendral/guides
[`decision-log.md`](https://git.dendral.net/dendral/guides/src/branch/master/decision-log.md), asks for a Date part,
and the code review reads the shared guide. On 2026-12-23 the review stopped two Cards for a missing Date part:

- [card 712: The public site gives each changed style sheet and script a new address, so a returning visitor's browser loads it at once instead of the old copy for four hours](https://git.dendral.net/dendral/conductor/issues/712)
- [card 722: The Performance charts fill within a minute of each Deploy, and a failed read shows and runs again, instead of leaving the charts empty for ten minutes with no reason](https://git.dendral.net/dendral/conductor/issues/722)

Each such stop costs one more full CI round, about 25 minutes. Of the newest eleven records, five had the line.

## Decision

The TechLead picked this option in
[card 726: The decision log of Conductor asks for a Date line, as the shared guide does, so the code review stops failing Cards for a line that our own README forbids](https://git.dendral.net/dendral/conductor/issues/726).
The Owner approved the Card with the move into Build.

A new record has the four parts of the shared guide: Date, Context, Decision and Consequences. The Date line has the
form `**Date:** Wed 2026-12-23`, and holds the day of the decision. The name of the record keeps its UTC time.

## Alternatives

- **Teach the code review the exception of Conductor.** Rejected: every reader must then know two rules.
- **Drop the Date part from the shared guide.** Rejected: the numbered records of the other repos hold no
  date in their names.

## Consequences

- An Engineer writes a record once, and the code review finds no missing part.
- A record holds two times: the day of the decision, and the UTC time of its file. The two days can differ.
- The old records stay as written, so some of them have no Date line.
