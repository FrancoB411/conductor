# A Deploy That Ran Out of Time Runs Again

**Date:** Sat 2026-12-26

**Status:** accepted. The Owner approved the choice with
[card 783: Conductor tries a deploy again when its build ran out of time, instead of giving up on that version](https://git.dendral.net/dendral/conductor/issues/783).

## Context

On Sat 2026-12-26 the build of a good commit passed its limit of 240 seconds, because the load of the workstation was 85
on 14 CPU threads. Conductor never tried the commit again, so the version waited for the next merge. Deploy gave one
answer for two kinds of failure.

## Decision

1. **The failed-commit file holds the kind of the failure,** `out of time` or `failed`, the count of the tries and the
   time of the last try.
2. **A commit that ran out of time gets at most three tries, at least 10 minutes apart.** A commit that failed gets one
   try.
3. **A smoke test with no result in time is `out of time`. A smoke test that gave an error is `failed`.** The standby ends
   its test at four fifths of the smoke time, so its error reaches the working copy in time.
4. **The TechLead's to-do list and the change failure rate hold only a commit that failed for good.** This changes point 2
   and point 4 of
   [A Failed Deploy Is One Item on the TechLead's To-Do List](20261205053641-a-failed-deploy-is-one-to-do-item.md):
   the check of Deploy hands no Fact for a commit that it tries again.

Rejected alternatives:

- **A higher limit than 240 seconds, alone.** A busier hour passes each limit, and a build that hangs holds on longer.
- **A wait until the load is low.** On a busy day nothing goes live.
- **A higher CPU priority for the build than for CI.** No single line gives it: Conductor and all Engineers share one
  group of systemd, and a higher priority for the build alone needs root.

## Consequences

- A merged version goes live within about 20 minutes after a busy time, with no act of a person.
- A build that always hangs runs three times before the TechLead hears of it.
- An older failed Deploy stays on the to-do list while a newer commit waits for its next try.
