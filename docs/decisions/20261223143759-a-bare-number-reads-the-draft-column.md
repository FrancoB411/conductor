# A Bare Number in a Grant Line Reads the Draft Column of the Board

## Context

The Owner types "build 712" in the TechLead's chat, and the bare number names one Card that the StateKeeper holds. After
a start the StateKeeper holds no Card in Draft, because the Board Sensor reads the Cards of Build and Review only. On
2026-12-22 a Deploy started a new release, and the Owner's next "Build 712" made no grant. A Card that the Owner starts
is nearly always in Draft, so the short form could fail after each Deploy.

## Decision

The TechLead chose option A of
[card 713: Conductor starts the Draft Card that the Owner names with "build 712" after a restart too, instead of granting nothing because it forgot the Card](https://git.dendral.net/dendral/conductor/issues/713):

- **A. Read the Draft column when a line names a bare number.** Conductor adds the Cards in Draft to the Cards that the
  StateKeeper holds. The read costs nothing for any other line, and it sees a Card of another repo with the same number.

Rejected:

- **B. Read the Draft column in each reconcile.** Each pass reads Gitea many more times, for Cards that wait on the
  Owner.
- **C. Read the Draft column once at the start.** Conductor still does not know a Card that enters Draft while a webhook
  is lost.

## Consequences

- A bare number names the same Card before and after a restart.
- Each line with a bare number waits for one read of Gitea. The read has a time limit, because the prompt hook waits for
  the answer.
- When Conductor cannot read the Board, a number that no held Card has makes no grant, and the answer says why. The Owner
  then types `build <repo>#<n>`, which needs no read.
- When Conductor cannot read the Board, a held Card's number still makes a grant. In that case Conductor cannot see a
  Draft Card of another repo with the same number.
