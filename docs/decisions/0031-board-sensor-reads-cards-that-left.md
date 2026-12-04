# 0031: The Board Sensor Reads the Column of Each Card That Left Build and Review

**Date:** Thu 2026-12-03

**Status:** accepted for conductor#98. It changes [0024](0024-two-owner-approvals.md): it ends the Consequence "Until
conductor#98, a Card that comes back from Draft keeps its first approval".

## Context

The Owner's move into Build approves the Card as it stands, and the Owner stops a Card with a move back to Draft
([0024](0024-two-owner-approvals.md)). `Approval.approve/1` drops the Card's `:approved` Fact on a `Column` Fact of
Draft. But the Board Sensor read only the Build and Review columns, so it never sent that Fact. A Card that came back
kept its first `:approved` Fact, and Conductor wrote "changed after the move" against an old text. app-template#28 went
Build, Draft, Build, and Conductor saw no change at all (conductor#103).

conductor#49 forbids a read of every Card in Draft: the Board Sensor reports no Card that it never saw in Build or
Review.

## Decision

1. **The StateKeeper names the Cards it last saw in Build or Review** (`StateKeeper.cards_in/1`).
2. **The Board Sensor reads each of them that left.** After it reads Build and Review, it asks the GitHost Adapter for
   the column of each such Card that it did not find there.
   - A Card in Draft gets its `Column` Fact alone and at once, and loses its approval. The move back to Draft stops the
     Card: a newer pull request with a green CI must not first walk the Card on its old column, or Conductor merges the
     Card that the Owner stopped.
   - A Card in another column gets its pull request first, then its `Column` Fact, in the same order as a Card in Build
     or Review. A Card that the Owner merged and moved into Done reaches Done with its merged pull request.
3. **A Card in no column of the Board gets no Fact.** The Board Sensor skips it. Any other Gitea error stops the run
   of the Poller, as before.

Rejected:

- **Read the whole Draft column on each run of the Poller.** It reads every Card in Draft each time, though a Card
  leaves Build or Review rarely, and it is the read that conductor#49 forbids.
- **The Board Sensor keeps its own list of the Cards it saw.** The StateKeeper already holds each Card's last column,
  and saves it across a restart ([0011](0011-facts-in-sqlite.md)). A second list could disagree with it.

## Consequences

- The Owner's next move into Build approves the Card as it then stands.
- A Card that leaves costs one read of its column: on the next run of the Poller, the StateKeeper holds its new
  column, so no further read comes.
- The Board Sensor sees a column only when the Poller runs, every 10 s. When the Owner moves a Card from Build to Draft
  and back into Build between two runs, the Board Sensor sees no move, and the Card keeps its first approval. The
  webhooks of Card 7 (ROADMAP.md) report each move; conductor#103 starts an Engineer for such a Card.
- A Card that the Owner takes off the Board while it is in Build or Review costs one read of the whole Board on each run
  of the Poller. The `# shortcut:` in `lib/conductor/inputs/sensors/board.ex` names this limit and its upgrade.
