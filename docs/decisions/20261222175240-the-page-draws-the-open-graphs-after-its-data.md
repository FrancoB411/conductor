# The Progress Page Reads Less, and Draws the Open Graphs After Its Data

**Status:** accepted. The Owner asked for a fast page and for ready graphs on 2026-12-21. The TechLead chose the
approach in
[card 697: The Progress page shows all its data in under 2 seconds and then draws the open milestones' graphs in the background, instead of loading for up to 5 seconds and drawing each graph only when its drawer opens](https://git.dendral.net/dendral/conductor/issues/697).

## Context

On 2026-12-21, nine loads of the Progress page took between 2.2 and 5.4 seconds. The lanes were mostly the slowest
part: they read every Stop of every Card, and the StateKeeper did no other work during that read. The page drew a graph
only after the Owner opened its drawer ([conductor#603](https://git.dendral.net/dendral/conductor/issues/603)), so the
Owner first saw a skeleton.

## Decision

1. **The lanes read the Stops of only the Cards that can have a lane.** These are the Cards whose Engineer runs, and
   the Cards of the build queue.
2. **The page draws the graph of each open milestone after it shows its data, one graph at a time.** The graph of a
   drawer that the Owner opened comes first, then those of the Cards in play, then the others.
3. **A Shipped graph waits for its drawer.** The number of Shipped milestones only grows.

## Alternatives

- **Keep the lanes in a cache.** Rejected: a cache can show an old state. The read is short once it reads only the
  Cards that it shows.
- **Draw every graph at each load.** Rejected:
  [conductor#499](https://git.dendral.net/dendral/conductor/issues/499) did this for the Shipped graphs, and the page
  went from 12 to 21 seconds.

## Consequences

- A drawer of an open milestone opens with its graph, once the page drew that graph.
- A drawer that the Owner opens early shows a skeleton. It waits for the graph that the page draws at that moment, and
  then for its own.
- Each open page receives the graph of each open milestone, also when the Owner opens no drawer.
