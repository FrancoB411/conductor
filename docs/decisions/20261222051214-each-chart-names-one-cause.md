# Each Chart of the Progress Tray Names One Cause

**Date:** Mon 2026-12-21

**Status:** accepted. The Owner reviewed the tray on 2026-12-20. The TechLead wrote the design in
[card 671: The Progress tray splits the CI wait and the lead time into their parts, counts only the Owner's Delays, and counts a failed change from Deploy, RollBack, smoke and nightly results, instead of measures that hide their cause or read nothing](https://git.dendral.net/dendral/conductor/issues/671).
The Engineer of card 671 decided items 3 to 6. This record replaces items 1, 3 and 4 of
[Today's measures on read](20261219180010-todays-measures-on-read.md).

## Context

Three measures misled the Owner. The CI wait was high for many short rounds, and the lead time held the wait for a
free Engineer. The Delays counted waits that needed no one. The change failure rate read only the status of each
merge commit. CI runs on one commit of master each night, so the rate was 0 at all times.

## Decision

1. **Each misleading measure becomes its parts.** The CI wait becomes the CI rounds per Card and the minutes per
   round. The lead time becomes the wait for an Engineer and the time from Build to merge.
2. **The Delays are those that the Owner ends**, by `Conductor.Core.Stops.ender/1`.
3. **The Stops give the rounds and the waits.** One `ci-running` Stop is one CI round, and one `engineer-waiting` Stop
   is one wait in the Build queue. So a Card that the Owner dragged into Build has a wait too.
4. **A merge takes the next result of each CI job of master.** The result comes from its own merge commit, or from the
   first later merge commit of its repo that has one. So a red nightly run fails each merge since the run before it.
5. **Conductor keeps each failed Deploy 30 days**, in the table `failed_deploys`. Its home is Conductor's own record.
6. **The targets keep the Owner's old totals.** The 3.5 h of lead time are 1 h of wait and 2.5 h of work. The 20 min of
   CI per Card are 3 rounds of under 7 min.

## Alternatives

- **A new page of CI details.** Rejected by the TechLead: a second page splits the Owner's view.
- **Read the failed-commit file for the rate.** Rejected: it holds the last failure only, and the next good Deploy
  deletes it.
- **Write each failed Deploy in the Action log.** Rejected: a Deploy is no Command, and
  [card 636](https://git.dendral.net/dendral/conductor/issues/636) deletes that table.
- **Find the nightly run by the event in the name of its status.** Rejected: the Engineer could not confirm the event
  name that Gitea writes for a scheduled run. The next result of each job needs no event name.
- **Count a red nightly run for the newest merge only.** Rejected: the card counts each merge whose next run is red.

## Consequences

- One red nightly run can turn the rate of a day far over its target. The Engineer limit follows the rate of the week.
- Conductor saves a day soon after the Owner's midnight, before the nightly run at 08:00 UTC. So a saved day or week
  misses the result of the night after its last merge. The tray shows it.
- A nightly run on a commit that no Card's pull request merged counts in no measure.
- The saved days and weeks before this record keep the old names `ci_wait` and `lead_time`.
