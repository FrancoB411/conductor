# Conductor Reads Each CI Job by Its Own Name

**Date:** Sat 2026-12-26

**Status:** accepted. The TechLead picked it in
[card 775: Conductor reads the result of each CI job itself, instead of two extra jobs that wait in line to repeat it](https://git.dendral.net/dendral/conductor/issues/775).

## Context

The branch protection of Gitea once asked for one check, `PR QA / test`. So
[card 416](https://git.dendral.net/dendral/conductor/issues/416) kept a gate job `test`, and
[card 438](https://git.dendral.net/dendral/conductor/issues/438) kept a job `e2e` for the two parts of the browser tests.
Both only repeated the results of other jobs. Each one waited for a free place of the runner. In run 24851 a Card waited
21 minutes for them.

Conductor already takes its required checks from the jobs of the CI files on master, each one by its name. The job `test`
gave one more thing: it failed when a job was skipped. Conductor and Gitea both read a skipped job as passed.

## Decision

1. **Each CI job checks something itself.** The jobs `e2e`, `test` and `pr-current` are gone.
2. **No job of a pull request can be skipped as a whole.** A test of the CI files keeps this rule. The suite and the job
   `lint-workflows` both run it, so a skip of the suite alone does not hide it.
3. **The branch protection of master names each real job.** The Owner changes that list by hand when a job comes or goes.

Rejected alternatives:

- **More runner places for short jobs.** That is one more runner to keep, for jobs that check nothing.
- **Remove only `e2e`.** The job `test` still waits for a place.
- **Conductor reads a skipped job as not passed.** That changes the rule for each repo, and an app repo can skip a job on
  purpose.
- **Conductor merges a pull request that removes a required check, with a grant.** A check goes away about twice a year,
  and one merge by the Owner does the same with no code.

## Consequences

- CI ends when its last real job ends, and a red job names itself.
- A pull request that removes a CI job waits for that job, because master still names it. The Owner merges it by hand.
- The app repos and the app template keep their gate jobs.
