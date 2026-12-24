# The Cards of Each Day Come From the Saved Measures

**Date:** Wed 2026-12-23

**Status:** accepted. The Owner chose the look, and the TechLead picked the source, in
[card 733: The Progress page draws how many Cards got done on each of the last 30 days, instead of only the count of today](https://git.dendral.net/dendral/conductor/issues/733).
The Engineer of card 733 decided items 4 and 5.

## Context

The Progress page showed the count of today and the hours of one day. So a slow week looked the same as a good one.
The table `measures` already keeps each day for 400 days.

## Decision

1. **The tile "Cards done per day" reads the 29 full days before today from the table `measures`.** The count of today
   is the count of "Merged today".
2. **The tile uses the chart of the other tiles.** `trend_line/1` gets the labels of its axis as an input, so the hours
   and the days share one chart. The Owner: "I like the shallower graph because it matches all the others and it's just
   as easy to read."
3. **The tile has no goal and no color of a missed goal.** The Owner set no goal for a day.
4. **The normal range is the 10th to the 90th percentile of the full days.** The other tiles have a fixed range, but
   nobody named one for a day. With fewer than 7 saved days, the tile shows no range.
5. **An hour or a day with no value is a gap in the line of each chart.** Before, a chart drew half of a line over the
   gap. A value between two gaps shows as a small dot.

## Alternatives

- **A taller chart with its own scale.** Rejected by the Owner.
- **Count the merged pull requests of 30 days on Gitea at each load.** Rejected: it is slow.
- **A new table.** Rejected: the table `measures` holds the counts.

## Consequences

- The tile needs the table `measures`.
  [Card 636: Conductor reads measures, the Action log, session states and ends, review scores and grant uses from their homes, and migrations drop their six tables, instead of six copies in SQLite](https://git.dendral.net/dendral/conductor/issues/636)
  plans to delete it, so that card first needs another source for the tile, or keeps the table.
- The range follows the output. A month of slow days lowers it.
- A day that Conductor saved before 2026-12-19 has the old name `deploy_frequency`. From 2027-01-20 no such day is in
  the 30 days, and the code that reads the old name can go.
