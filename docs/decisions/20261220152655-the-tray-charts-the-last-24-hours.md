# The Progress Tray Charts the Last 24 Hours

**Date:** 2026-12-20

**Status:** accepted. The Owner decided it on 2026-12-20: "Why don't we make it rolling 24 hours?" The TechLead wrote
the design in
[card 619: The Progress tray charts each measure over the last 24 hours, instead of the hours since the Owner's midnight](https://git.dendral.net/dendral/conductor/issues/619).
It replaces item 2 of [Today's measures on read](20261219180010-todays-measures-on-read.md), for the tray only.

## Context

The tray sliced today into hours from the Owner's midnight. At 1:15 AM the Owner saw four of the six charts empty. A
chart needs two hours with a value, and a rate measure had no merge since midnight. The headline "CI wait per Card
(p90)" showed the CI wait of one Card.

## Decision

1. **The tray's window is the last 24 hours.** It starts at the hour of now less 23 hours, so the hour of now is the
   24th (`Conductor.Core.Measures.today/1`). The two counts cover their own hour. The four rate measures cover the
   merges from the start of the window to the end of each hour.
2. **"Merged today" still counts from the Owner's midnight.** The page sums the hours of "Cards merged per hour" from
   the newest 12 AM on the Owner's clock. The night rule and the axis read the Owner's clock hour of each point.
3. **The today Fact keeps one name for each window.** The StateKeeper uses the kept Fact while it covers the start of
   the window. So a new hour empties no chart before the next read of the Measures Sensor. A new window gives one
   `MeasuresChanged` Event, so an open page gains each new hour.

## Alternatives

- **A trailing 24-hour value at each hour of a chart.** Rejected: it needs 48 hours of merges and 24 computes at each
  read.
- **Keep the day, and draw a chart of one point.** Rejected by the Owner: the chart still empties at midnight, and a
  headline rests on one Card.

## Consequences

- The first rate value of the window covers only the merges of its first hour.
- A clock label closer than 3 hours to "now" gives way to "now".
- An open Progress page loads its snapshot again once each hour.
- The saved day and week, the `measures` query and the Engineer limit keep their periods.
