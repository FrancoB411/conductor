# Each Failed Job Is Read on Its Own

**Date:** Wed 2026-12-23

**Status:** accepted. The TechLead picked the design in
[card 737: Conductor reads every Card of the Board and every failed job of a commit, instead of stopping at one CI log that is missing or at the first job with an Owner step](https://git.dendral.net/dendral/conductor/issues/737).
It replaces one part of [An Owner step is a generic log line](20261221214225-an-owner-step-is-a-generic-log-line.md):
when the GitHost Sensor reads the logs of a red commit.

## Context

The GitHost Sensor read the logs of all failed jobs of a red commit together, once, at the first red job. This had two
faults:

- When Gitea gave an error for one log, the read crashed. The Board Sensor reads one Card after another, so each later
  Card got no read.
- When the first red job named an Owner step, a test that failed later on the same commit never reached the Engineer.

## Decision

1. **The read of the pull request names each red job.** It reads the statuses of the commit already, so this is no new
   call. The address of a job tells a new run of the same check from the old one.
2. **The Sensor reads the log of each red job once.** It reads only the log of a job that the `PullRequest` Fact does
   not hold.
3. **A log that Gitea cannot give is a failed job with no log.** Conductor writes one warning at each failed read, and
   reads that log again after a minute. The job names no Owner step, so the Engineer hears of the red CI.

## Alternatives

- **Catch each crash of a Card in the Board Sensor.** Rejected as the only change: the Card with the missing log then
  keeps an old state, and no text gives the reason.
- **Read each log in each pass.** Rejected: a log is about 4 MB, and a pass runs every 10 seconds.

## Consequences

- One missing log stops no other Card and hides no other job.
- A missing log can hold an Owner step. Then the Engineer gets a prompt for a failure that only the Owner clears, until
  Conductor reads the log.
- Any other error of Gitea in the read of a Card still ends the pass, as before.
