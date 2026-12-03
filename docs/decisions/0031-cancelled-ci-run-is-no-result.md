# 0031: A Cancelled CI Run Is No Result, Not Red CI

**Date:** Thu 2026-12-03

**Status:** accepted. The TechLead wrote conductor#108 from the overnight watch.

## Context

On the night of Wed 2026-12-02, Conductor told the Engineers of conductor#77, #79, #96 and #97 "CI ended red on
commit ..." more than once each, and no check had failed. A close and reopen of a pull request (`make rerun-pr`) starts
a new set of runs on the same commit, and CI's concurrency rule cancels the older set. Gitea writes each cancelled job
as a commit status `failure` with the description `Canceled after <time>`. That status is the newest status of its
check, so Gitea's combined state of the commit is `failure` until the new run of that check writes its own status.
The Gitea module read the combined state as the CI result ([ADR 0020](0020-tell-engineer-on-red-ci.md)).

## Decision

1. **The Gitea module reads a cancelled run as no result.** When the combined state is `failure` or `error`, and each
   red status of the commit is a cancelled job, the module gives the CI result `pending`. `CIEnded` then fails, and
   Conductor waits for the newer run.
2. **A real failure stays red.** When one red status is not a cancelled job, the module gives Gitea's combined state.
3. **The module finds a cancelled job by its description** (`Canceled` at the start), in the status answer it already
   reads. Rejected: a read of the Actions runs of the commit. It is one more call for each Card on each tick, and the
   status answer already names the cancelled jobs.
4. **The rule lives in the Gitea module**, the anti-corruption layer of the GitHost. No CheckStep and no Fact knows of a
   cancelled run.

## Consequences

- An Engineer gets a red-CI message only when a check really failed, and spends no turn on a cancelled run.
- A run that somebody cancels by hand, with no newer run, leaves the Card at `CIEnded` with no message. The Owner sees
  the Card wait in Build.
- The rule depends on Gitea's description of a cancelled job. When a Gitea upgrade changes the description, Conductor
  reads a cancelled run as red again, as before this record, and the Gitea contract test of conductor#108 shows the change
  when its cassette is recorded again.
