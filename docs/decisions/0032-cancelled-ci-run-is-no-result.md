# 0032: A Cancelled CI Run Is No Result While a Newer Run Goes On

**Date:** Thu 2026-12-03

**Status:** accepted. The TechLead wrote conductor#108 from the overnight watch, and reviewed pull request 112.

## Context

On the night of Wed 2026-12-02, Conductor told the Engineers of conductor#77, #79, #96 and #97 "CI ended red on
commit ..." more than once each, and no check had failed. A close and reopen of a pull request (`make rerun-pr`) starts
a new set of runs on the same commit, and CI's concurrency rule cancels the older set. Gitea writes each cancelled job
as a commit status `failure` with the description `Canceled after <time>`. Gitea's combined state of the commit is then
`failure` until the new run of each check writes its own status. The GitHost Adapter read the combined state as the CI
result ([Tell the Engineer once](20261202000610-tell-engineer-on-red-ci.md)).

## Decision

1. **The GitHost Adapter reads a cancelled run as no result while a newer run goes on.** When each red Gitea Actions
   job of the commit was cancelled, and another job of the commit is `pending`, the Adapter gives the CI result
   `pending`. `CIEnded` then fails, and Conductor waits for the newer run.
2. **A cancel with no newer run stays red.** When no job of the commit is pending, the Adapter gives `failure`. A run
   that somebody cancelled by hand, or that Gitea cancelled, gets the red-CI message, so the Card never waits for a
   human to notice.
3. **A real failure stays red.** When one red job was not cancelled, the Adapter gives `failure`.
4. **The Adapter finds a cancelled job by its description** (`Canceled` at the start), in the status answer it already
   reads. Rejected: a read of the Actions runs of the commit. It is one more call for each Card on each tick, and the
   status answer already names the cancelled jobs. Rejected: a time limit from `updated_at`. It needs a clock read in
   the Adapter, and a pending check already shows that a newer run goes on.
5. **The rule lives in the GitHost Adapter**, the anti-corruption layer of the Git host. No CheckStep and no Fact knows
   of a cancelled run. One function of the Gitea Adapter, `combined/1`, gives the CI result from the jobs of the
   commit. It holds this rule and the rules of [ADR 0033](0033-engineer-from-the-build-stage.md): only a status that a
   Gitea Actions job wrote counts, and a `skipped` or a `warning` job counts as passed.

## Consequences

- An Engineer gets a red-CI message only when a check really failed, or when a cancelled run has no newer run.
- The rule depends on Gitea's description of a cancelled job. When a Gitea upgrade changes the description, Conductor
  reads a cancelled run as red again, as before this record. The contract test of conductor#108 replays a recorded
  answer, so it shows the change only after the Engineer records its cassette again.
