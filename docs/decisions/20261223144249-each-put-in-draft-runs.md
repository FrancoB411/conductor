# Each put_in_draft Runs, Except a Second One in the Same Second

**Status:** accepted. The TechLead picked this option in
[card 714: Conductor puts a Card back in Draft each time the TechLead asks, instead of dropping the second request for up to 30 days](https://git.dendral.net/dendral/conductor/issues/714).
The Owner approved the Card with the move into Build.

## Context

The fingerprint of `put_in_draft` was `<card>:put_in_draft`, with no time. ObanUniqueJob drops a Command while it
keeps a job with the same fingerprint, and it keeps an ended job for up to 30 days. So the first request worked. When
the Card left the Board later, Conductor dropped the next request, and the Card stayed off the Board.

## Decision

The fingerprint of `put_in_draft` holds the time of the Clock, as the fingerprint of `link_blocker` does. Conductor
runs each request, and drops only a second request in the same second.

## Alternatives

- **Read the column first, and drop the request only for a Card on the Board.** Rejected: `GitHost.add/2` already
  makes this check, and the check would get a second home.
- **Give ObanUniqueJob a period with an end.** Rejected: it changes every Command. A start of an Engineer must stay
  unique ([0005](0005-engineer-start.md), item 2).

## Consequences

- A Card that left the Board goes back to Draft with one request.
- A request for a Card in Draft runs and changes nothing. A request for a Card in a later column stops, and the Card
  stays there.
- Conductor keeps one job for each request, until the Pruner deletes it.
