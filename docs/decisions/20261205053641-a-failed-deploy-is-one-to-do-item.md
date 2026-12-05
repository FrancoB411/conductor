# A Failed Deploy Is One Item on the TechLead's To-Do List

## Context

A failed Deploy keeps the old copy and writes `~/conductor/deploy-failed` ([0028](0028-blue-green-deploy.md)). No one
read the file until a Card that should be live was not. On Fri 2026-12-04 the TechLead learned of a failed migrate step
from a start by hand. conductor#213 gives the TechLead one message for each failed Deploy, with the commit, the failed
step and the end of the log. The TechLead's to-do list (the `to_do` Query) is where Conductor asks the TechLead to act
([a Delay starts one alert](20261204204344-a-delay-starts-one-alert.md)). Its items so far are the Stops of Cards.

## Decision

1. **The file holds the step and the end of the build log.** `deploy-failed` holds the commit, the failed step
   (`checkout`, `build`, `migrate`, `smoke test`, or `the Deploy job` for a crash), the error, and the last 2,000 bytes
   of the build log of the copy. The error of a failed command no longer holds its output: the end of the build log
   holds it.
2. **The check of Deploy hands the file to the StateKeeper.** At each check (every 60 s), and at once after a failure,
   `Deploy.Check` sends a `DeployFailed` Fact: the failed Deploy of the file, or one with no commit when the file names
   none. The StateKeeper keeps the newest one in memory. A restart loses it, and the next check gives it again.
3. **The TechLead's list shows it as one item, first.** The item has no Card, the Cause `deploy-failed`, and the
   commit, the step, the error and the log tail. `Conductor.Core.Helpers.Redact` replaces each secret by its form. The
   file names one commit, so the list holds one such item, however often the check reads master at that commit.
4. **A Deploy that passes deletes the file.** The item stays until the next Deploy passes, or the Owner deletes the
   file to try the commit again. A commit after a broken one holds its change, so it fails too, and names itself.

## Alternatives

- **A Sensor of the Poller pass reads the file.** Rejected: Inputs may read a file only through an Adapter, and the
  Poller pass runs in a copy with no Deploy too. The check already reads the file at each pass.
- **A Stop in the `stops` table.** Rejected: a Stop belongs to a Card, and a failed Deploy has no Card yet. The
  TechLead files it.
- **An Event and a Command that comment on a Card.** Rejected: the Card does not exist yet, and the to-do list is where
  Conductor asks the TechLead to act. A message outside Gitea is conductor#207.

## Consequences

- The TechLead sees a failed Deploy at the next to-do Query, with no read of a file by hand.
- `deploy-failed` holds at most about 4 KB: two parts of at most 2,000 characters each.
- The item gives no time of the failure.
