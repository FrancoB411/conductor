# Each Wait Runs From a Time That Gitea or Oban Saved

**Date:** Sat 2026-12-19

**Status:** accepted. The Owner's rule, through the TechLead, in
[card 533: Conductor times "No CI started" from Gitea's push time and the Engineer's start from its start job, instead of from timers in memory](https://git.dendral.net/dendral/conductor/issues/533).
It replaces point 1 of [A starting Engineer has no Stop](20261215224349-a-starting-engineer-has-no-stop.md).

## Context

The StopRecorder kept two times in memory. The first was the time since a required check of a Card's newest commit
had no status, for "No CI started after". The second was the time since a Card's Engineer started with no hook, for
the start budget. A restart of Conductor, such as each Deploy, set both to the restart. So a stuck Card got a fresh 10 or 5
minutes at each Deploy, and the TechLead heard of it late. The Owner's rule: state lives in the Card on Gitea, in the Oban job queue, or in
memory only when neither can hold it.

## Decision

1. **"No CI started after" runs from Gitea's time of the newest push.** The Gitea Adapter reads the timeline of the
   open pull request. It gives the time of the newest `pull_push` item as `pushed_at` of the PullRequest Fact. Gitea
   writes that item at each push after the open of the pull request. Gitea writes no item for the commits that open
   the pull request (seen on gitea.com). So with no item, the time is the pull request's `created_at`.
2. **The start budget runs from the insert time of the Card's start job.** StopTable reads the newest completed
   Command that moves each Card from Oban's jobs table, at each Clock Fact, beside the Command in flight. When that
   Command is a `start_engineer` or a `restart_engineer`, one Rule of `Conductor.Core.Stops` gives
   `engineer-not-started` from its insert time. The Rule applies to a Card in Build that the Build queue does not hold.
   The Card has no session, or a session with no hook.

Rejected: the committer date of the head commit as the push time. A commit can wait on the Engineer's machine before
the push. So its date can be far older than the push. It also needs one more call. The pull request's `created_at` is
a time that Gitea saw.

Rejected: the newest completed start job alone, as card 533 first planned. `StateKeeper.CardTable` deletes the jobs
that ran only when a Card steps into Done, not into Build. Take a Card that went back to Draft and then into Build again.
It keeps the start of its earlier Build. So it would get `engineer-not-started` at once, while it waits on Conductor's
next Command. Only the newest Command that moves the Card tells what it waits on, as the in-memory record `acted` of
conductor#496 does.

The rejection of point 1 of the earlier record no longer holds. "Each Clock Fact would read the jobs table":
`StopTable.acting/0` reads it at each Clock Fact since conductor#492. "A start that ran long ago would still give a
time": a later Command that moves the Card ends that time. The Rule reads the time only for a Card in Build
whose session sent no hook.

## Consequences

- A restart of Conductor keeps the end of each wait. "No CI started" and `engineer-not-started` reach the TechLead
  at the same time as with no restart.
- Each read of an open pull request makes one more Gitea call, for its timeline.
- A Card state saved before this change has no push time: it gets no "No CI started" text until the GitHost Sensor
  reads it again.
- A Card in Build whose Engineer ended, and whose newest Command that moves it is its start, gets
  `engineer-not-started`: the TechLead restarts it.
