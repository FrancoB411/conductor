# A `ci-running` Stop Belongs to One Push

**Date:** Thu 2026-12-24

**Status:** accepted. The TechLead named the options and the pick in
[card 747: The Performance tray counts one CI round for each push, instead of one more each time a Comment reaches the Engineer](https://git.dendral.net/dendral/conductor/issues/747),
and the Owner moved the Card into Build.

## Context

The Performance tray counts each `ci-running` Stop that CI ends as one CI round. A working Engineer or a running
Command ended that Stop, also while the same CI ran. So a Comment during CI gave two short rounds in place of one, and
the time budget of a CI that hangs started again. On 2026-12-19 the `stops` table held 162 such split Stops.

## Decision

1. **A `ci-running` Stop stays open while the walk stops at a Check of CI and no newer push came.** A turn of the
   Engineer or a Command within the acting budget does not end it.
2. **A newer push ends it at the time of the push**, from the Git host (`pushed_at`). The wait on the new CI is a second
   Stop, which never starts before that push.
3. **The end of CI ends it at the Clock Fact that first shows that end.** The Engineer's newest hook can be older than
   the end of CI, so it gives no time here. The ender is `ci`, also when a prompt came.
4. **The Stop past "No CI started after" stays as it was.** So do a dialog, a question of the Engineer and a
   `conductor-error`: each still ends the wait.

Rejected alternatives:

- **Join the parts in `measures.ex`.** The table holds no push, so two real rounds could join, and the Delay stays late.
- **Count the CI runs of Gitea.** It needs a new read for each merged Card, and the Delay stays late.
- **Keep the Stop with no look at the push.** A push in a turn would hide a second round. This was the plan of
  [card 584: The Stops keep one ci-running Stop while the Engineer works or Conductor tells it, and record the ender from Known.ender, instead of ending and starting the Stop again](https://git.dendral.net/dendral/conductor/issues/584).

## Consequences

- The Progress page shows "CI" for the Card also while its Engineer answers a Comment.
- The split Stops of the past stay in the table. The tray shows the last 24 hours, so it is right one day after the
  Deploy.
- A question of the Engineer while CI runs still splits the Stop.
